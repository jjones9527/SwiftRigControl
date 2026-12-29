import Foundation
import Darwin

/// One connected UDP socket to the radio, delivering datagrams in arrival order.
///
/// A plain BSD socket, `connect()`-ed to the radio, as Hamlib's
/// `icom_network_session_socket_open` does (`network_session.c:305`,
/// upstream `ba5c3640c`). Before v1.7.0 this was an `NWConnection`, and on
/// the 2026-12-25 bench (row 6.4) an IC-9700 with auto-reconnect never came
/// back after a cable pull: once the interface had gone down and up, every
/// new connection in the process stayed short of `.ready` until the 3 s
/// timeout, while a fresh process connected at once. Network.framework
/// leaves `.waiting` only on a path change it notices, and its path state
/// lives in the process. `connect()` asks the kernel's routing table afresh
/// each time, the same table a fresh process sees, and fails at once instead
/// of waiting when there is no route.
///
/// One reader thread per socket feeds an `AsyncStream`; a single consumer
/// reads it, which keeps packets in the order they arrived: the sequence
/// tracker depends on it.
struct IcomLANSocket: Sendable {
    let role: IcomLAN.SocketRole
    /// Datagrams and receive errors as they happen; finishes when the socket
    /// is closed (or its descriptor is unusable).
    let events: AsyncStream<Event>
    /// The socket's local port, which the connection-info request reports to the radio.
    let localPort: UInt16
    /// The local IPv4 address the kernel chose for this route.
    let localIPv4: (UInt8, UInt8, UInt8, UInt8)

    private let descriptor: IcomLANDescriptor

    /// What the reader thread saw.
    enum Event: Sendable, Equatable {
        /// One datagram, whole.
        case packet([UInt8])
        /// A hard receive error (`errno`), reported once until the next
        /// datagram. The socket keeps receiving.
        case receiveError(Int32)
        /// A send that failed (`errno`, or 0 for a short send), reported
        /// each time. Like a receive error it ends nothing; it names the
        /// cause if silence follows.
        case sendError(Int32)
    }

    /// Why a socket could not be opened: the error the session reports, and
    /// the last system error behind it, for the reconnect history.
    struct OpenFailure: Error {
        let error: any Error
        let detail: String
    }

    /// Opens a UDP socket to `host:port`, retrying until `timeout` while the
    /// network is unreachable or the local address is taken.
    ///
    /// - Parameter localPort: Bind to this local port. The CI-V and audio
    ///   sockets need a port known before they are pointed at the radio's
    ///   assigned ports, because the connection-info request has to say where
    ///   the radio should send; ``reserveLocalPorts(_:)`` finds free ones.
    /// - Parameter localAddress: Interface address to bind when `localPort` is given.
    /// - Throws: ``IcomLANError/handshakeTimeout(step:)`` with step `"socket"`
    ///   when no attempt succeeded in time, ``IcomLANError/invalidHost(_:)``
    ///   when the host does not resolve or the system refuses the socket for
    ///   another reason, or `CancellationError`.
    static func open(
        role: IcomLAN.SocketRole, host: String, port: UInt16,
        localPort: UInt16? = nil, localAddress: String? = nil, timeout: Duration = .seconds(3)
    ) async throws -> IcomLANSocket {
        do {
            return try await openReportingFailure(
                role: role, host: host, port: port, localPort: localPort, localAddress: localAddress,
                timeout: timeout)
        } catch let failure as OpenFailure {
            throw failure.error
        }
    }

    /// ``open(role:host:port:localPort:localAddress:timeout:)``, throwing an
    /// ``OpenFailure`` that keeps the system error behind the failure.
    static func openReportingFailure(
        role: IcomLAN.SocketRole, host: String, port: UInt16,
        localPort: UInt16? = nil, localAddress: String? = nil, timeout: Duration = .seconds(3)
    ) async throws -> IcomLANSocket {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        let remote = try await IcomLANDescriptor.resolve(host, before: deadline)
        var local: in_addr?
        if localPort != nil, let localAddress {
            local = try await IcomLANDescriptor.resolve(localAddress, before: deadline)
        }

        // Unreachable while an interface is down, or the address briefly in
        // use: worth retrying until the deadline, after 20 ms and then at
        // doubling intervals up to 200 ms. Anything else will not pass. The
        // last pause is cut to the time left and one more try made at the
        // deadline: giving up when a whole pause no longer fit ended the
        // retries up to 200 ms early, more when sleeps overran under load.
        var pause = 20
        while true {
            switch IcomLANDescriptor.connect(to: remote, port: port, localAddress: local, localPort: localPort) {
            case .success(let descriptor):
                return start(descriptor, role: role)
            case .failure(let failure):
                let detail = "\(failure.call): \(String(cString: strerror(failure.code))) (\(failure.code))"
                guard IcomLANDescriptor.isRetryable(failure.code) else {
                    throw OpenFailure(error: IcomLANError.invalidHost(host), detail: detail)
                }
                let left = ContinuousClock.now.duration(to: deadline)
                guard left > .zero else {
                    throw OpenFailure(error: IcomLANError.handshakeTimeout(step: "socket"), detail: detail)
                }
                try await Task.sleep(for: min(.milliseconds(pause), left))
                pause = min(pause * 2, 200)
            }
        }
    }

    private static func start(_ descriptor: IcomLANDescriptor, role: IcomLAN.SocketRole) -> IcomLANSocket {
        let (stream, continuation) = AsyncStream<Event>.makeStream(bufferingPolicy: .unbounded)
        continuation.onTermination = { _ in descriptor.close() }
        descriptor.startReading(role: role, into: continuation)
        let address = descriptor.localAddress
        return IcomLANSocket(
            role: role, events: stream, localPort: address.port, localIPv4: address.octets,
            descriptor: descriptor)
    }

    /// Sends one datagram. A failure is not thrown: it arrives on
    /// ``events`` as ``Event/sendError(_:)``, after the datagrams received
    /// before it, and the radio going away usually shows as silence or a
    /// receive error instead (the kernel reports an ICMP refusal on
    /// whichever call comes next).
    ///
    /// - Returns: The failure's code (`errno`, or 0 for a short send), also
    ///   reported on ``events``; `nil` when the datagram went out.
    @discardableResult
    func send(_ bytes: [UInt8]) -> Int32? {
        descriptor.send(bytes)
    }

    /// Datagrams on ``events`` that the session has not handled yet.
    var unhandledPackets: Int { descriptor.unhandledPackets }

    /// Called once for each ``Event/packet(_:)`` the session has handled.
    func packetHandled() {
        descriptor.packetHandled()
    }

    /// Sends one datagram. A BSD `send` has handed the datagram to the kernel
    /// when it returns, so closing straight afterwards cannot discard it (the
    /// reason this exists: a radio that never sees the disconnect keeps the
    /// session slot for about 20 seconds).
    func sendAndWait(_ bytes: [UInt8]) async {
        descriptor.send(bytes)
    }

    /// Closes the socket. The reader thread releases the descriptor, at the
    /// latest after its 100 ms receive guard.
    func close() {
        descriptor.close()
    }

    /// Asks the system for `count` free UDP ports, all different, and
    /// releases them.
    ///
    /// Every probe socket stays bound until the last one has its port: a
    /// probe closed at once can be given straight back to the next probe,
    /// and the CI-V and audio ports came out equal about once in 20,000
    /// tries (measured 2026-12-08), which failed the connect with
    /// `invalidHost`. The ports are released before the session's sockets
    /// bind them: a socket bound to a real interface address beside a
    /// still-held wildcard probe is refused with `EADDRINUSE`.
    ///
    /// There is a small window before the ports are bound again; if another
    /// socket takes one, `open` retries until its timeout and the connect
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
