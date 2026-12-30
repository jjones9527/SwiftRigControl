import Foundation
import Network

// MARK: - Client Session
//
// One rigctld client connection. Split from RigControlServer.swift to keep
// it under the 500-line soft cap.

/// Represents a single client connection to the rigctld server
actor ClientSession {
    /// TCP connection
    private let connection: NWConnection

    /// Command handler
    private let handler: RigctldCommandHandler

    /// Command parser
    private let parser = RigctldCommandParser()

    /// Response mode (default or extended)
    private var responseMode: RigctldProtocol.ResponseMode = .default

    /// This connection's `vfo_opt` (rigctld keeps it per client).
    private var vfoMode: Bool

    /// Longest a reply may wait for the client to take it; see
    /// ``RigControlServer/clientSendTimeout``.
    private let sendTimeout: Duration

    /// Whether the session is active
    private var isActive = false

    /// Byte buffer holding data read from the socket but not yet
    /// dispatched as a complete command line. See `LineBuffer`
    /// for the fragmentation/coalescing rationale.
    private var lineBuffer = LineBuffer()

    /// Set once the peer's end of stream has been delivered. It can arrive in
    /// the same read as the last bytes, and no read may follow it.
    private var peerFinished = false

    /// The server's network queue (not the main queue; MacWinlink #841).
    private let queue: DispatchQueue

    private let clientID: Int
    private let eventHandler: (@Sendable (RigControlServerEvent) -> Void)?

    init(connection: NWConnection, handler: RigctldCommandHandler, vfoMode: Bool,
         sendTimeout: Duration = RigControlServer.clientSendTimeout,
         queue: DispatchQueue, clientID: Int = 0,
         eventHandler: (@Sendable (RigControlServerEvent) -> Void)? = nil) {
        self.connection = connection
        self.handler = handler
        self.vfoMode = vfoMode
        self.sendTimeout = sendTimeout
        self.queue = queue
        self.clientID = clientID
        self.eventHandler = eventHandler
    }

    func start() async {
        isActive = true

        connection.stateUpdateHandler = { [weak self] newState in
            Task {
                await self?.handleConnectionStateChange(newState)
            }
        }

        connection.start(queue: queue)

        // Start receiving commands
        await receiveCommands()
    }

    func close() async {
        isActive = false
        connection.cancel()
    }

    // MARK: - Command Processing

    private func receiveCommands() async {
        while isActive {
            do {
                let line = try await receiveLine()

                guard !line.isEmpty else { continue }

                // Parse and execute command
                let reply = await processCommand(line)

                // Send response. A client that stops reading fails here
                // after `sendTimeout` and the connection closes, as in
                // Hamlib rigctld (rigctld.c:1650-1656 at 814b01163).
                try await send(reply)

                // Check for quit command
                if case .quit = try? parser.parse(line) {
                    await close()
                    break
                }
            } catch {
                // Connection error, close session
                await close()
                break
            }
        }
    }

    private func processCommand(_ line: String) async -> String {
        var request: RigctldRequest
        do {
            request = try RigctldRequest.parse(line, parser: parser)
        } catch is RigctldCommandParser.ParseError {
            return RigctldWireFormat.parseErrorReply(for: line, sessionExtended: responseMode == .extended,
                                                     vfoMode: vfoMode)
        } catch {
            return RigctldResponse.error(.internalError).formatDefault()
        }
        // A session in extended mode (`\set_ext_response 1`) answers every
        // command as if it carried Hamlib's `+` prefix.
        let effective = responseMode == .extended && !request.extended
            ? RigctldRequest(command: request.command, extended: true, separator: "\n",
                             vfo: request.vfo, arguments: request.arguments)
            : request

        // `H <channel>` is followed by one value per field the channel
        // declares (rigctl_parse.c:1237-1505); read them before dispatching.
        if case .setChannel(let target, _) = request.command,
           let fields = await handler.channelBodyFields(target: target) {
            do {
                // rigctld sends the extended header, then each field's
                // prompt, before it reads the value (rigctl_prompt_stream,
                // rigctl_parse.c:1512-1530 at 814b01163).
                if effective.extended {
                    try await send(RigctldWireFormat.header(name: request.command.longName,
                                                            request: effective, vfoMode: vfoMode))
                }
                guard let body = try await readChannelBody(fields, prompting: effective.extended) else {
                    return RigctldResponse.error(.invalidParam, command: request.command)
                        .format(request: effective, vfoMode: vfoMode, includeHeader: false)
                }
                request = RigctldRequest(command: .setChannel(target: target, body: body),
                                         extended: request.extended, separator: request.separator,
                                         vfo: request.vfo, arguments: request.arguments)
            } catch {
                return RigctldResponse.error(.internalError).formatDefault()
            }
            let response = await handler.handle(request)
            return response.format(request: effective, vfoMode: vfoMode, includeHeader: !effective.extended)
        }

        let response: RigctldResponse
        switch request.command {
        case .setExtendedResponse(let enabled):
            responseMode = enabled ? .extended : .default
            response = .ok(command: request.command)
        case .checkVFO:
            response = RigctldResponse(value: vfoMode ? "1" : "0", command: request.command)
        case .setVFOOpt(let enabled):
            vfoMode = enabled
            response = .ok(command: request.command)
        default:
            let clock = ContinuousClock()
            let started = clock.now
            response = await handler.handle(request)
            if let eventHandler, let event = RigControlServerEvent.forCommand(
                request.command, line: line, response: response, client: clientID,
                duration: clock.now - started) {
                eventHandler(event)
            }
        }
        return response.format(request: effective, vfoMode: vfoMode)
    }

    /// Reads `H`'s values, prompting for each in extended mode. Returns nil
    /// at the first value that does not scan: rigctld stops there with
    /// RIG_EINVAL (`CHECK_PREPARED_ARG`, rigctl_parse.c:1229), and whatever
    /// the client sends next is read as commands.
    ///
    /// rigctld scans the values with `fscanf` conversions (`scanfc`), so they
    /// may share lines, and the text it has not consumed when it stops (after
    /// the last value, or at a refused one) is read as the next command
    /// (``RigctldChannelBodyScanner``): it goes back to the front of the line
    /// buffer.
    private func readChannelBody(_ fields: [RigctldCommandHandler.ChannelBodyField],
                                 prompting: Bool) async throws -> [String]? {
        var scanner = RigctldChannelBodyScanner()
        var body: [String] = []
        defer { if let rest = scanner.remainder { lineBuffer.pushFront(rest) } }
        for field in fields {
            if prompting { try await send(field.prompt) }
            while scanner.needsLine {
                scanner.feed(try await receiveLine())
            }
            let token: String?
            switch field.scan {
            case .integer: token = scanner.nextInteger(hex: false)
            case .hex: token = scanner.nextInteger(hex: true)
            case .string(let width): token = scanner.nextString(maxLength: width)
            }
            guard let token, field.accepts(token) else { return nil }
            body.append(token)
        }
        return body
    }

    // MARK: - I/O

    private func receiveLine() async throws -> String {
        // If the buffer already holds a complete line from a
        // previous coalesced read, return it immediately without
        // touching the socket. This is what makes pipelined sends
        // (case 2 in LineBuffer's doc) work.
        while true {
            if let line = lineBuffer.nextLine() {
                return line
            }
            // No complete line yet — pull the next chunk off the
            // wire and append. Loop back to try again.
            let chunk: Data
            do {
                chunk = try await receiveChunk()
            } catch RigControlServerError.connectionClosed {
                // Peer closed: answer a final command that had no newline.
                if let rest = lineBuffer.takeRemainder() { return rest }
                throw RigControlServerError.connectionClosed
            }
            lineBuffer.append(chunk)
        }
    }

    /// Read one chunk of bytes off the socket. Throws
    /// `.connectionClosed` when the peer closes with no more data.
    private func receiveChunk() async throws -> Data {
        if peerFinished { throw RigControlServerError.connectionClosed }
        let (chunk, finished): (Data, Bool) = try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { data, _, isComplete, error in
                if let data = data, !data.isEmpty {
                    continuation.resume(returning: (data, isComplete))
                } else if isComplete || error == .posix(.ENODATA) {
                    // ENODATA: a read after the end of stream, which some
                    // macOS versions report instead of `isComplete`.
                    continuation.resume(throwing: RigControlServerError.connectionClosed)
                } else if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    // NWConnection can call the completion with no
                    // data and no isComplete when a receive was
                    // satisfied by an empty flush (rare). Return
                    // an empty chunk so the caller loops and tries
                    // again.
                    continuation.resume(returning: (Data(), false))
                }
            }
        }
        peerFinished = finished
        return chunk
    }

    /// Hands `formatted` to the socket, failing if the client has not made
    /// room for it within ``sendTimeout``.
    ///
    /// Hamlib rigctld sets `SO_SNDTIMEO` to `RIGCTLD_SEND_TIMEOUT_SECONDS`
    /// (2 s, rigctld_client.h:18 at 814b01163) on every client socket
    /// (rigctld.c:1430-1433, rigctld_client.c:459-490). A reply that cannot
    /// be written in that time fails, and rigctld closes that connection
    /// (rigctld.c:1650-1656). The reply is written after the rig lock is
    /// released, so the stall costs only that client. Here the reply is
    /// written after ``RigctldCommandHandler`` has released its command
    /// gate, so other clients carry on the same way. `SO_SNDTIMEO` bounds
    /// each blocked write; this bounds the whole reply, which for rigctld's
    /// replies (a few kB at most) is the same thing in practice.
    private func send(_ formatted: String) async throws {
        let data = Data(formatted.utf8)
        let connection = connection
        let timeout = sendTimeout
        let outcome = SendOutcome()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            outcome.arm(continuation)
            let timer = Task {
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled else { return }
                // Cancelling the connection also fails the pending send.
                if outcome.finish(throwing: RigControlServerError.connectionClosed) { connection.cancel() }
            }
            connection.send(content: data, completion: .contentProcessed { error in
                timer.cancel()
                if let error {
                    outcome.finish(throwing: error)
                } else {
                    outcome.finish(throwing: nil)
                }
            })
        }
    }

    private func handleConnectionStateChange(_ newState: NWConnection.State) async {
        switch newState {
        case .ready:
            break  // Connection is ready
        case .waiting:
            break  // Waiting for network
        case .preparing:
            break  // Preparing connection
        case .setup:
            break  // Setting up connection
        case .failed, .cancelled:
            await close()
        @unknown default:
            break
        }
    }
}

/// Resumes a send's continuation once: from the send completion or from
/// the timeout, whichever comes first.
private final class SendOutcome: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?

    func arm(_ continuation: CheckedContinuation<Void, Error>) {
        lock.withLock { self.continuation = continuation }
    }

    /// Returns true if this call resumed the continuation.
    @discardableResult
    func finish(throwing error: Error?) -> Bool {
        let pending: CheckedContinuation<Void, Error>? = lock.withLock {
            defer { continuation = nil }
            return continuation
        }
        guard let pending else { return false }
        if let error { pending.resume(throwing: error) } else { pending.resume() }
        return true
    }
}
