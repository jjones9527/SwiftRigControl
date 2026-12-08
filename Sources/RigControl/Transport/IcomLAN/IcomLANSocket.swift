import Foundation
import Network
import Darwin

/// One connected UDP socket to the radio, delivering datagrams in arrival order.
///
/// `NWConnection` runs its callbacks on a dispatch queue, so the receive loop
/// feeds an `AsyncStream` from there. A single consumer reads each stream,
/// which keeps packets in the order they arrived: the sequence tracker
/// depends on it. (`TCPSerialTransport` is the precedent for using
/// `NWConnection` from an actor.)
struct IcomLANSocket: Sendable {
    let role: IcomLAN.SocketRole
    /// Datagrams as they arrive; finishes when the connection fails or closes.
    let packets: AsyncStream<[UInt8]>
    /// The socket's local port, which the connection-info request reports to the radio.
    let localPort: UInt16
    /// The local IPv4 address the system chose for this route.
    let localIPv4: (UInt8, UInt8, UInt8, UInt8)

    private let connection: NWConnection

    /// Opens a UDP socket to `host:port` and waits until it is ready.
    ///
    /// - Parameter localPort: Bind to this local port. The CI-V and audio
    ///   sockets need a port known before they are pointed at the radio's
    ///   assigned ports, because the connection-info request has to say where
    ///   the radio should send. Hamlib gets this by creating the socket first
    ///   and `connect()`-ing it later; `NWConnection` cannot be re-pointed, so
    ///   a free port is held with ``reserveLocalPort()`` instead.
    /// - Parameter localAddress: Interface address to bind when `localPort` is given.
    static func open(
        role: IcomLAN.SocketRole, host: String, port: UInt16,
        localPort: UInt16? = nil, localAddress: String? = nil, timeout: Duration = .seconds(3)
    ) async throws -> IcomLANSocket {
        guard let remotePort = NWEndpoint.Port(rawValue: port) else { throw IcomLANError.invalidHost(host) }
        let parameters = NWParameters.udp
        if let localPort, let local = NWEndpoint.Port(rawValue: localPort) {
            let address = localAddress.map { NWEndpoint.Host($0) } ?? .ipv4(.any)
            parameters.requiredLocalEndpoint = .hostPort(host: address, port: local)
            parameters.allowLocalEndpointReuse = true
        }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: remotePort, using: parameters)
        let (stream, continuation) = AsyncStream<[UInt8]>.makeStream(bufferingPolicy: .unbounded)

        try await waitUntilReady(connection, host: host, timeout: timeout)

        guard case .hostPort(let localHost, let boundPort)? = connection.currentPath?.localEndpoint,
              case .ipv4(let address) = localHost else {
            connection.cancel()
            throw IcomLANError.invalidHost(host)
        }
        let octets = Array(address.rawValue)
        guard octets.count == 4 else {
            connection.cancel()
            throw IcomLANError.invalidHost(host)
        }

        // One receive in flight at a time; each completion yields the datagram
        // and posts the next, so arrival order is preserved.
        @Sendable func receiveNext() {
            connection.receiveMessage { data, _, _, error in
                if let data, !data.isEmpty { continuation.yield(Array(data)) }
                if error == nil { receiveNext() } else { continuation.finish() }
            }
        }
        receiveNext()
        continuation.onTermination = { _ in connection.cancel() }

        return IcomLANSocket(
            role: role, packets: stream, localPort: boundPort.rawValue,
            localIPv4: (octets[0], octets[1], octets[2], octets[3]), connection: connection)
    }

    /// Waits for `.ready`, or throws `handshakeTimeout(step: "socket")` after
    /// `timeout`.
    ///
    /// An unresolvable host name or a missing network leaves the connection
    /// in `.waiting`, which never resumes the state continuation by itself. A
    /// task group waits for every child, so the timeout alone could not end
    /// the wait (pre-v1.5.0 review I2): cancelling the waiting child now
    /// cancels the connection, whose `.cancelled` state resumes it.
    private static func waitUntilReady(_ connection: NWConnection, host: String, timeout: Duration) async throws {
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    try await withTaskCancellationHandler {
                        try await withCheckedThrowingContinuation { (resume: CheckedContinuation<Void, Error>) in
                            let once = OnceFlag()
                            connection.stateUpdateHandler = { state in
                                switch state {
                                case .ready:
                                    if once.take() { resume.resume() }
                                case .failed, .cancelled:
                                    if once.take() { resume.resume(throwing: IcomLANError.invalidHost(host)) }
                                default:
                                    break
                                }
                            }
                            connection.start(queue: DispatchQueue(label: "IcomLANSocket"))
                            // Cancelled before start: the handler may never
                            // see a state change.
                            if Task.isCancelled, once.take() { resume.resume(throwing: CancellationError()) }
                        }
                    } onCancel: {
                        connection.cancel()
                    }
                }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    throw IcomLANError.handshakeTimeout(step: "socket")
                }
                defer { group.cancelAll() }
                try await group.next()
            }
        } catch {
            connection.cancel()
            throw error
        }
    }

    /// Sends one datagram. UDP: a failure surfaces later as silence or a
    /// receive error, never here.
    func send(_ bytes: [UInt8]) {
        connection.send(content: Data(bytes), completion: .idempotent)
    }

    /// Sends one datagram and returns once the system has taken it.
    ///
    /// Used for the final disconnect packets: cancelling an `NWConnection`
    /// straight after `send` can discard the queued datagram, and a radio that
    /// never sees the disconnect keeps the session slot for about 20 seconds.
    func sendAndWait(_ bytes: [UInt8]) async {
        await withCheckedContinuation { (resume: CheckedContinuation<Void, Never>) in
            connection.send(content: Data(bytes), completion: .contentProcessed { _ in resume.resume() })
        }
    }

    func close() {
        connection.cancel()
    }

    /// Asks the system for a free UDP port and keeps it bound until the
    /// reservation is released.
    ///
    /// The reservation socket sets `SO_REUSEADDR` and `SO_REUSEPORT`, as
    /// `allowLocalEndpointReuse` does on the connection, so ``open(role:host:port:localPort:localAddress:timeout:)``
    /// can bind the same port beside it while any other plain `bind` is
    /// refused. Release it once the socket that uses the port is open.
    static func reserveLocalPort() -> IcomLANPortReservation? {
        let descriptor = socket(AF_INET, SOCK_DGRAM, 0)
        guard descriptor >= 0 else { return nil }
        var on: Int32 = 1
        let size = socklen_t(MemoryLayout<Int32>.size)
        guard setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &on, size) == 0,
              setsockopt(descriptor, SOL_SOCKET, SO_REUSEPORT, &on, size) == 0 else {
            Darwin.close(descriptor)
            return nil
        }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = INADDR_ANY.bigEndian
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = bound == 0 ? withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        } : -1
        guard named == 0 else {
            Darwin.close(descriptor)
            return nil
        }
        return IcomLANPortReservation(descriptor: descriptor, port: UInt16(bigEndian: address.sin_port))
    }
}

/// A free local UDP port, held bound until the session's own socket has it.
///
/// The connection-info request tells the radio the CI-V and audio ports
/// before the `NWConnection`s that use them exist. The port used to be found
/// with a probe socket that was closed at once, which left a window in which
/// any other socket bound to port 0 could be given the same port. The
/// connection then waited in `.waiting(EADDRINUSE)` until the three-second
/// socket timeout and the connect failed with `handshakeTimeout(step:
/// "socket")` (reproduced in isolation on 2026-12-08 by binding the port in
/// the gap). Holding the port closes the window.
final class IcomLANPortReservation: @unchecked Sendable {
    let port: UInt16
    private let lock = NSLock()
    private var descriptor: Int32

    init(descriptor: Int32, port: UInt16) {
        self.descriptor = descriptor
        self.port = port
    }

    /// Closes the reservation socket. Safe to call more than once.
    func release() {
        lock.lock()
        defer { lock.unlock() }
        guard descriptor >= 0 else { return }
        Darwin.close(descriptor)
        descriptor = -1
    }

    deinit { release() }
}

/// Lets exactly one of several racing completions resume a continuation.
private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var taken = false

    func take() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if taken { return false }
        taken = true
        return true
    }
}
