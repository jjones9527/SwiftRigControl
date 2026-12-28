import Foundation
import Network
import Testing
@testable import RigControl

/// Starts `server` on a port the system chooses and returns it.
///
/// A random pick from a range collided under `--parallel`: a listener bound
/// to `127.0.0.1` and one bound to every interface can share a port (the
/// address reuse `RigControlServer` sets allows it), and a client then
/// reached the other test's server, which answered for its own radio or
/// closed the connection when that test ended.
func startOnFreePort(_ server: RigControlServer) async throws -> UInt16 {
    try await server.start(port: 0)
    return try #require(await server.port)
}

/// Minimal line-oriented TCP client over Network.framework.
final class TestClient: @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "RigctldTestClient")

    private init(connection: NWConnection) {
        self.connection = connection
    }

    static func connect(host: NWEndpoint.Host = "127.0.0.1", port: UInt16) async throws -> TestClient {
        let connection = NWConnection(
            host: host,
            port: NWEndpoint.Port(rawValue: port)!,
            using: .tcp
        )
        let client = TestClient(connection: connection)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let once = Once()
            // A refused connection parks in `.waiting` indefinitely, which
            // would hang the whole test run.
            client.queue.asyncAfter(deadline: .now() + 5) {
                once.run { continuation.resume(throwing: RigError.timeout) }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: once.run { continuation.resume() }
                case .waiting(let error), .failed(let error):
                    once.run { continuation.resume(throwing: error) }
                case .cancelled: once.run { continuation.resume(throwing: RigControlServerError.connectionClosed) }
                default: break
                }
            }
            connection.start(queue: client.queue)
        }
        return client
    }

    /// Sends `command` and collects the reply through its `RPRT` line.
    func request(_ command: String) async throws -> String {
        try await send(command + "\n")
        var reply = ""
        while !reply.contains("RPRT") {
            guard let chunk = try await receive(timeout: 2) else {
                throw RigControlServerError.connectionClosed
            }
            reply += chunk
        }
        return reply
    }

    /// Sends `command` and collects exactly `lines` newline-terminated lines.
    /// Hamlib getters print values without an `RPRT` trailer.
    func request(_ command: String, lines: Int) async throws -> String {
        try await send(command + "\n")
        var reply = ""
        while reply.filter({ $0 == "\n" }).count < lines {
            guard let chunk = try await receive(timeout: 2) else {
                throw RigControlServerError.connectionClosed
            }
            reply += chunk
        }
        return reply
    }

    /// True if the peer closes or resets the connection without sending
    /// data; false if it stays open (times out) or sends anything.
    func waitForClose() async -> Bool {
        do {
            return try await receive(timeout: 2) == nil
        } catch RigError.timeout {
            return false
        } catch {
            return true
        }
    }

    func close() {
        connection.cancel()
    }

    /// Closes only this side's write direction, as `shutdown(SHUT_WR)` does.
    func halfClose() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: nil, contentContext: .finalMessage, isComplete: true,
                            completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    /// Sends `text` and closes the write direction in one operation, so the
    /// bytes and the end of stream reach the server together.
    func sendAndHalfClose(_ text: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: Data(text.utf8), contentContext: .finalMessage, isComplete: true,
                            completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    /// Reads whatever arrives next (up to the timeout) without waiting for `RPRT`.
    func readAvailable(timeout: TimeInterval = 2) async throws -> String? {
        try await receive(timeout: timeout)
    }

    func sendRaw(_ text: String) async throws { try await send(text) }

    private func send(_ text: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: Data(text.utf8), completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    /// Next chunk as text, or `nil` when the peer has closed.
    private func receive(timeout: TimeInterval) async throws -> String? {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String?, Error>) in
            let once = Once()
            queue.asyncAfter(deadline: .now() + timeout) {
                once.run { continuation.resume(throwing: RigError.timeout) }
            }
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, isComplete, error in
                once.run {
                    if let data, !data.isEmpty {
                        continuation.resume(returning: String(decoding: data, as: UTF8.self))
                    } else if isComplete {
                        continuation.resume(returning: nil)
                    } else if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: "")
                    }
                }
            }
        }
    }
}

/// Runs a closure at most once across threads.
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func run(_ body: () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard !done else { return }
        done = true
        body()
    }
}
