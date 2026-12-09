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
    ///   a free port is reserved with ``reserveLocalPorts(_:)`` instead.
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
    ///
    /// A connection refused its local address with `EADDRINUSE` is restarted
    /// until the timeout, after 20 ms and then at doubling intervals up to
    /// 200 ms: Network.framework leaves `.waiting` only when the path changes,
    /// never because the address came free. Network.framework sometimes gives
    /// a new socket the local port the previous socket to the same radio
    /// address had, and a reopen or reconnect straight after a close can find
    /// that socket not yet gone. Seen on 2026-12-08 as about one LAN test run
    /// in 60 failing with `handshakeTimeout(step: "socket")`; a socket that
    /// timed out had been given the port of the control socket closed just
    /// before it. Hamlib does not meet this: it `connect()`s a plain socket
    /// and the kernel picks a free port (`network_session.c:309`).
    private static func waitUntilReady(_ connection: NWConnection, host: String, timeout: Duration) async throws {
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    try await withTaskCancellationHandler {
                        try await withCheckedThrowingContinuation { (resume: CheckedContinuation<Void, Error>) in
                            let once = OnceFlag()
                            let queue = DispatchQueue(label: "IcomLANSocket")
                            let backoff = RestartBackoff()
                            connection.stateUpdateHandler = { state in
                                switch state {
                                case .ready:
                                    if once.take() { resume.resume() }
                                case .failed, .cancelled:
                                    if once.take() { resume.resume(throwing: IcomLANError.invalidHost(host)) }
                                case .waiting(.posix(.EADDRINUSE)):
                                    queue.asyncAfter(deadline: .now() + backoff.next()) {
                                        if case .waiting = connection.state { connection.restart() }
                                    }
                                default:
                                    break
                                }
                            }
                            connection.start(queue: queue)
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

    /// Asks the system for `count` free UDP ports, all different, and
    /// releases them.
    ///
    /// Every probe socket stays bound until the last one has its port: a
    /// probe closed at once can be given straight back to the next probe,
    /// and the CI-V and audio ports came out equal about once in 20,000
    /// tries (measured 2026-12-08), which failed the connect with
    /// `invalidHost`. The ports are released before the session's sockets
    /// bind them: an `NWConnection` bound to a real interface address
    /// beside a still-held probe is refused with `EADDRINUSE`, and only
    /// loopback allows it.
    ///
    /// There is a small window before the ports are bound again; if another
    /// socket takes one, `open` restarts until its timeout and the connect
    /// is reported as failed.
    static func reserveLocalPorts(_ count: Int) -> [UInt16]? {
        var descriptors: [Int32] = []
        defer { descriptors.forEach { Darwin.close($0) } }
        var ports: [UInt16] = []
        for _ in 0..<count {
            let descriptor = socket(AF_INET, SOCK_DGRAM, 0)
            guard descriptor >= 0 else { return nil }
            descriptors.append(descriptor)
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_addr.s_addr = INADDR_ANY.bigEndian
            let bound = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard bound == 0 else { return nil }
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let named = withUnsafeMutablePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
            }
            guard named == 0 else { return nil }
            ports.append(UInt16(bigEndian: address.sin_port))
        }
        return ports
    }
}

/// The delays between restarts of a connection refused its local address.
/// Used only on the connection's own serial queue.
private final class RestartBackoff: @unchecked Sendable {
    private var milliseconds = 20

    func next() -> DispatchTimeInterval {
        defer { milliseconds = min(milliseconds * 2, 200) }
        return .milliseconds(milliseconds)
    }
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
