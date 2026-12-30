import Foundation
import Network

/// TCP server for rigctld-compatible rig control.
///
/// Provides network access to a RigController using the Hamlib rigctld protocol.
/// Supports multiple simultaneous client connections with both Default and Extended
/// response protocols.
///
/// ## Features
/// - TCP server on configurable port (default: 4532)
/// - Multiple simultaneous clients, up to ``maxClients`` (default 32)
/// - Hamlib rigctld protocol compatibility
/// - Both Default and Extended response modes
/// - Thread-safe actor-based concurrency
///
/// ## Usage
/// ```swift
/// let rig = try RigController(
///     radio: .Icom.ic7600(),
///     connection: .serial(path: "/dev/cu.IC-7600", baudRate: 19200)
/// )
/// try await rig.connect()
///
/// let server = RigControlServer(rigController: rig)
/// try await server.start(port: 4532)
///
/// print("rigctld server listening on port 4532")
///
/// // Server runs until stopped
/// await server.stop()
/// ```
///
/// ## Client Connection
/// Clients can connect using any TCP client:
/// ```bash
/// # Using telnet
/// telnet localhost 4532
///
/// # Using netcat
/// nc localhost 4532
///
/// # Using rigctl (Hamlib)
/// rigctl -m 2 -r localhost:4532
/// ```
public actor RigControlServer {
    /// Server state
    private enum State {
        case stopped
        case starting
        case running
        case stopping
    }

    /// Shared by all client sessions to serialize complete commands.
    private let commandHandler: RigctldCommandHandler

    /// The queue the listener and every client connection run on. Not the
    /// main queue: through v1.6.0 they ran there, so while the host app's main
    /// thread was busy no client was answered, not even `T 0` (MacWinlink
    /// #841). An unkey must not depend on the app's UI.
    private nonisolated let queue = DispatchQueue(label: "RigControlServer.network")

    /// Receives connection and keying events, for the host app's log.
    public nonisolated let eventHandler: (@Sendable (RigControlServerEvent) -> Void)?

    /// Numbers the clients for ``RigControlServerEvent``.
    private var nextClientID = 1

    /// TCP listener
    private var listener: NWListener?

    /// Active client sessions
    private var sessions: [ClientSession] = []

    /// Hamlib `rigctld`'s default for `-N` / `--max-clients`
    /// (upstream `2870074`, `doc/man1/rigctld.1`).
    public static let defaultMaxClients = 32

    /// Most clients served at once. A connection that arrives while
    /// this many are open is closed immediately; the open ones are not
    /// disturbed. Matches Hamlib `rigctld -N`.
    public nonisolated let maxClients: Int

    /// Initial VFO-argument mode for each connection, like `rigctld -o`
    /// (`--vfo`). Hamlib's default is off: `\chk_vfo` answers 0 and clients
    /// send commands without a VFO token. A client may change its own
    /// connection with `\set_vfo_opt`.
    public nonisolated let vfoMode: Bool

    /// Local address the listener binds to, like `rigctld -T`
    /// (`--listen-addr`). `nil`, the default, listens on every interface,
    /// as Hamlib `rigctld` does without `-T`. Use
    /// ``RigControlServer/loopbackAddress`` to accept clients on this Mac
    /// only.
    public nonisolated let listenAddress: String?

    /// Server state
    private var state: State = .stopped

    /// Port the server is listening on
    public private(set) var port: UInt16?

    /// Initialize with a rig controller
    ///
    /// ```swift
    /// // Serve at most four clients, e.g. WSJT-X, fldigi and two loggers.
    /// let server = RigControlServer(rigController: rig, maxClients: 4)
    /// // Behave like `rigctld -o`: clients send a VFO on every command.
    /// let vfoServer = RigControlServer(rigController: rig, vfoMode: true)
    /// // Behave like `rigctld -T 127.0.0.1`: only apps on this Mac connect.
    /// let localServer = RigControlServer(rigController: rig,
    ///                                    listenAddress: RigControlServer.loopbackAddress)
    /// ```
    ///
    /// - Parameters:
    ///   - rigController: The rig controller to serve
    ///   - maxClients: Most clients served at once (default 32, as
    ///     Hamlib `rigctld`). Must be at least 1.
    ///   - vfoMode: Start each connection in VFO-argument mode, as
    ///     `rigctld -o` does (default off, as Hamlib).
    ///   - listenAddress: A numeric IPv4 or IPv6 address of this Mac to
    ///     listen on, as `rigctld -T` does. `nil` (the default) listens on
    ///     every interface, as before. An address that is not numeric, or
    ///     not on this Mac, makes ``start(port:)`` throw
    ///     ``RigControlServerError/cannotBind(port:)``.
    ///   - eventHandler: Called, on a queue of the server's, when a client
    ///     connects, is turned away or leaves, when a client sets PTT, and when
    ///     a command takes longer than ``slowCommandThreshold``. `nil` (the
    ///     default) reports nothing.
    public init(rigController: RigController, maxClients: Int = RigControlServer.defaultMaxClients,
                vfoMode: Bool = false, listenAddress: String? = nil,
                eventHandler: (@Sendable (RigControlServerEvent) -> Void)? = nil) {
        precondition(maxClients > 0, "maxClients must be at least 1")
        self.commandHandler = RigctldCommandHandler(rigController: rigController)
        self.maxClients = maxClients
        self.vfoMode = vfoMode
        self.listenAddress = listenAddress
        self.eventHandler = eventHandler
    }

    /// A command that takes longer than this is reported as
    /// ``RigControlServerEvent/slowCommand(client:command:duration:)``.
    public static let slowCommandThreshold: Duration = .seconds(1)

    /// Start the server
    ///
    /// Returns once the port is bound, so a client can connect straight away.
    ///
    /// Listens on ``listenAddress`` if one was given, otherwise on every
    /// interface.
    ///
    /// - Parameter port: TCP port to listen on (default: 4532)
    /// - Throws: ``RigControlServerError/alreadyRunning``, or
    ///   ``RigControlServerError/cannotBind(port:)`` if the port is
    ///   unavailable or ``listenAddress`` cannot be bound
    public func start(port: UInt16 = RigctldProtocol.defaultPort) async throws {
        guard state == .stopped else {
            throw RigControlServerError.alreadyRunning
        }

        state = .starting

        // Create TCP listener
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true

        guard let listener = Self.makeListener(parameters: parameters, port: port,
                                               listenAddress: listenAddress) else {
            state = .stopped
            throw RigControlServerError.cannotBind(port: port)
        }

        self.listener = listener
        self.port = port

        // Configure new connection handler
        listener.newConnectionHandler = { [weak self] connection in
            Task {
                await self?.handleNewConnection(connection)
            }
        }

        // Configure state update handler
        let (states, continuation) = AsyncStream<NWListener.State>.makeStream()
        listener.stateUpdateHandler = { [weak self] newState in
            continuation.yield(newState)
            Task {
                await self?.handleListenerStateChange(newState)
            }
        }

        // `NWListener.start` returns before the port is bound; a failure, and
        // any client that connects too early, only show up later.
        listener.start(queue: queue)
        let bound = await Self.becomesReady(states)

        // `stop()` may have run while the port was being bound.
        guard self.listener === listener else { return }
        guard bound else {
            listener.cancel()
            self.listener = nil
            self.port = nil
            state = .stopped
            throw RigControlServerError.cannotBind(port: port)
        }

        state = .running
    }

    /// Waits for the listener to settle: `true` once it is accepting.
    private static func becomesReady(_ states: AsyncStream<NWListener.State>) async -> Bool {
        for await state in states {
            switch state {
            case .ready: return true
            case .failed, .waiting, .cancelled: return false
            default: continue
            }
        }
        return false
    }

    /// Stop the server
    public func stop() async {
        guard state == .running || state == .starting else { return }

        state = .stopping

        // Close all client sessions
        for session in sessions {
            await session.close()
        }
        sessions.removeAll()

        // Stop listener
        listener?.cancel()
        listener = nil
        port = nil

        state = .stopped
    }

    /// Check if server is running
    public var isRunning: Bool {
        state == .running
    }

    // MARK: - Connection Handling

    private func handleNewConnection(_ connection: NWConnection) {
        // Hamlib `rigctld` closes connections past its client limit
        // straight after `accept()` (upstream `2870074`). Without a
        // limit every connection got a session, so a misbehaving
        // client could open sessions without bound.
        // The listener accepts as soon as it is ready, which can be just
        // before `start` has resumed to mark the server running.
        let endpoint = "\(connection.endpoint)"
        guard state == .running || state == .starting, sessions.count < maxClients else {
            connection.start(queue: queue)
            connection.cancel()
            eventHandler?(.clientRejected(endpoint: endpoint))
            return
        }

        let clientID = nextClientID
        nextClientID += 1
        let session = ClientSession(
            connection: connection,
            handler: commandHandler,
            vfoMode: vfoMode,
            queue: queue,
            clientID: clientID,
            eventHandler: eventHandler
        )

        sessions.append(session)
        eventHandler?(.clientConnected(client: clientID, endpoint: endpoint))

        Task {
            await session.start()

            // Remove session when it closes
            removeSession(session)
            eventHandler?(.clientDisconnected(client: clientID))
        }
    }

    private func removeSession(_ session: ClientSession) {
        sessions.removeAll { $0 === session }
    }

    private func handleListenerStateChange(_ newState: NWListener.State) {
        switch newState {
        case .ready:
            break  // Server is ready
        case .failed(let error):
            print("rigctld server failed: \(error)")
            // While starting, `start` sees the failure itself and throws;
            // stopping here would make it return as if it had succeeded.
            guard state == .running else { break }
            Task {
                await self.stop()
            }
        case .cancelled:
            break  // Server was cancelled
        default:
            break
        }
    }
}

// MARK: - Line buffer

/// Line-buffered feed of bytes off a TCP socket. Handles the
/// three inconvenient realities of TCP:
///
/// 1. **Fragmentation.** A single logical command may arrive in
///    two or more `recv()` chunks (e.g. `T VFOA` then ` 1\n`).
/// 2. **Coalescing.** Multiple logical commands may arrive in a
///    single `recv()` chunk (e.g. `T VFOA 1\nT VFOA 0\n` in one
///    read — Direwolf's rapid PTT toggles under load, or client
///    Nagle aggregation).
/// 3. **Bytes without newlines are still bytes.** They must be
///    buffered, not dropped, or the next chunk's meaning is
///    scrambled.
///
/// Prior to v1.2.14, `ClientSession.receiveLine()` handled case 2
/// wrong (took the first line and discarded everything after) and
/// case 1 catastrophically wrong (returned an empty line and
/// dropped the partial bytes on the floor). Under Direwolf's PTT
/// storm during a MacWinlink Packet session, this manifested as
/// `T VFOA 0` seeing an 8-byte reply and `T VFOA 1` seeing a
/// 9-byte reply, both mapped by Hamlib to warning codes -9 and
/// -10 (macwinlink-releases#54 second followup).
///
/// Lines longer than ``maxLineLength`` bytes are dropped whole, up to
/// and including their `\n`. Before v1.2.20 the buffer had no limit,
/// so a client that never sent `\n` grew it without bound. No rigctld
/// command comes near the limit; Hamlib bounds its own command reads
/// the same way (`rigctl_parse.c`, upstream `c0adbb2`).
///
/// This buffer is internal to the module for test visibility.
struct LineBuffer {
    /// Longest line kept, in bytes, not counting the `\n`.
    static let maxLineLength = 4096

    private var data: Data = Data()

    /// Whether the bytes up to the next `\n` belong to a line already
    /// dropped for being too long.
    private var discardingOverlongLine = false

    /// Append `chunk` to the buffer.
    mutating func append(_ chunk: Data) {
        data.append(chunk)
        dropUnterminatedOverflow()
    }

    /// Pop the next `\n`-terminated line from the buffer, if any.
    /// Returns the line WITHOUT its trailing `\n`. Returns `nil`
    /// if the buffer doesn't yet contain a complete line — the
    /// caller must read more bytes and try again.
    ///
    /// The buffer retains any bytes after the consumed `\n` so
    /// subsequent calls see them, which is how case 2 (coalesced
    /// commands) is handled. Overlong lines are skipped.
    mutating func nextLine() -> String? {
        while let newlineIdx = data.firstIndex(of: 0x0A) {
            let lineBytes = data[data.startIndex..<newlineIdx]
            let tooLong = discardingOverlongLine || lineBytes.count > Self.maxLineLength
            // Lossy decode: a line with invalid UTF-8 still gets a reply (an
            // error) instead of vanishing and leaving the client waiting.
            let line = String(decoding: lineBytes, as: UTF8.self)
            // Drop the line + its trailing `\n` from the buffer.
            data.removeSubrange(data.startIndex...newlineIdx)
            discardingOverlongLine = false
            if !tooLong { return line }
        }
        dropUnterminatedOverflow()
        return nil
    }

    /// Discards a partial line once it passes the limit, and remembers
    /// to discard the rest of it when its `\n` arrives.
    private mutating func dropUnterminatedOverflow() {
        guard data.count > Self.maxLineLength,
              !data.contains(0x0A) else { return }
        data.removeAll()
        discardingOverlongLine = true
    }

    /// Takes the unterminated bytes left when the peer closed its side, as
    /// one last line. rigctld answers a final command that has no `\n`
    /// (`printf f | nc`), so a half-closed client still gets its reply.
    mutating func takeRemainder() -> String? {
        guard !data.isEmpty, !discardingOverlongLine else { return nil }
        defer { data.removeAll() }
        return String(decoding: data, as: UTF8.self)
    }

    /// True if the buffer holds no unconsumed bytes.
    var isEmpty: Bool { data.isEmpty }

    /// Byte count of unconsumed data. Test-visible for
    /// invariant checks.
    var count: Int { data.count }
}

// MARK: - Client Session

/// Represents a single client connection to the rigctld server
private actor ClientSession {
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

    /// Whether the session is active
    private var isActive = false

    /// Byte buffer holding data read from the socket but not yet
    /// dispatched as a complete command line. See `LineBuffer`
    /// for the fragmentation/coalescing rationale.
    private var lineBuffer = LineBuffer()

    /// Set once the peer's end of stream has been delivered. It can arrive in
    /// the same read as the last bytes, and no read may follow it.
    private var peerFinished = false

    /// The server's network queue (see ``RigControlServer``).
    private let queue: DispatchQueue

    private let clientID: Int
    private let eventHandler: (@Sendable (RigControlServerEvent) -> Void)?

    init(connection: NWConnection, handler: RigctldCommandHandler, vfoMode: Bool,
         queue: DispatchQueue, clientID: Int,
         eventHandler: (@Sendable (RigControlServerEvent) -> Void)?) {
        self.connection = connection
        self.handler = handler
        self.vfoMode = vfoMode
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

                // Send response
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
            // `H <channel>` is followed by one line per field the channel
            // declares (rigctl_parse.c:1159); read them before dispatching.
            if case .setChannel(let target, _) = request.command,
               let fields = await handler.channelBodyFields(target: target) {
                var body: [String] = []
                while body.count < fields.count {
                    body.append(try await receiveLine().trimmingCharacters(in: .whitespaces))
                }
                request = RigctldRequest(command: .setChannel(target: target, body: body),
                                         extended: request.extended, separator: request.separator,
                                         vfo: request.vfo, arguments: request.arguments)
            }
        } catch is RigctldCommandParser.ParseError {
            return RigctldResponse.error(.invalidParam).formatDefault()
        } catch {
            return RigctldResponse.error(.internalError).formatDefault()
        }
        // A session in extended mode (`\set_ext_response 1`) answers every
        // command as if it carried Hamlib's `+` prefix.
        let effective = responseMode == .extended && !request.extended
            ? RigctldRequest(command: request.command, extended: true, separator: "\n",
                             vfo: request.vfo, arguments: request.arguments)
            : request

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
            report(request.command, line: line, response: response, duration: clock.now - started)
        }
        return response.format(request: effective, vfoMode: vfoMode)
    }

    private func report(_ command: RigctldCommand, line: String, response: RigctldResponse,
                        duration: Duration) {
        guard let eventHandler else { return }
        if case .setPTT(let enabled) = command {
            let reply = response.formatDefault().trimmingCharacters(in: .whitespacesAndNewlines)
            eventHandler(.ptt(client: clientID, enabled: enabled, reply: reply, duration: duration))
        } else if duration > RigControlServer.slowCommandThreshold {
            eventHandler(.slowCommand(client: clientID, command: line, duration: duration))
        }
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

    private func send(_ formatted: String) async throws {
        guard let data = formatted.data(using: .utf8) else {
            throw RigControlServerError.encodingError
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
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

// MARK: - Events

/// What a ``RigControlServer`` reports to its `eventHandler`. Clients are
/// numbered from 1 in the order they connect.
public enum RigControlServerEvent: Sendable, Equatable {
    /// A client connected from `endpoint`.
    case clientConnected(client: Int, endpoint: String)
    /// A connection was closed unanswered: the server was full or stopping.
    case clientRejected(endpoint: String)
    /// A client's connection closed.
    case clientDisconnected(client: Int)
    /// A client set PTT (`T`); `reply` is the Hamlib reply, such as `RPRT 0`.
    case ptt(client: Int, enabled: Bool, reply: String, duration: Duration)
    /// Any other command took longer than
    /// ``RigControlServer/slowCommandThreshold``.
    case slowCommand(client: Int, command: String, duration: Duration)
}

// MARK: - Errors

/// Errors that can occur in the rig control server
public enum RigControlServerError: Error, LocalizedError {
    /// Server is already running
    case alreadyRunning

    /// Cannot bind to port
    case cannotBind(port: UInt16)

    /// Connection closed
    case connectionClosed

    /// Encoding error
    case encodingError

    public var errorDescription: String? {
        switch self {
        case .alreadyRunning:
            return "Server is already running"
        case .cannotBind(let port):
            return "Cannot bind to port \(port). Port may already be in use."
        case .connectionClosed:
            return "Connection closed"
        case .encodingError:
            return "Failed to encode response"
        }
    }
}
