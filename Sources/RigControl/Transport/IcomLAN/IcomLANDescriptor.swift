import Foundation
import Darwin

/// The BSD socket behind an ``IcomLANSocket``: creation, `connect()`, the
/// reader thread, sends, and a close that cannot race the reader.
///
/// Only the reader thread releases the descriptor. Closing it while `recv`
/// blocks on it in another thread would let the number be reused by an
/// unrelated socket that the reader then drains. `close()` therefore marks the
/// socket closed and shuts it down, which wakes `recv`; the reader leaves its
/// loop and closes the descriptor. `SO_RCVTIMEO` bounds every `recv` at
/// 100 ms either way, as Hamlib bounds its own (`network_session.c:349`,
/// `ICOM_NETWORK_SESSION_RECV_GUARD_MS`, upstream `ba5c3640c`).
final class IcomLANDescriptor: @unchecked Sendable {
    private let descriptor: Int32
    private let lock = NSLock()
    private var closed = false
    private var released = false
    /// Where the reader thread reports; sends report their errors here too.
    private var events: AsyncStream<IcomLANSocket.Event>.Continuation?
    /// Datagrams yielded to the stream that the session has not handled yet.
    private var unhandled = 0

    private init(_ descriptor: Int32) { self.descriptor = descriptor }

    deinit {
        // A socket that never started its reader (a failure between connect
        // and start) is released here.
        if !released { Darwin.close(descriptor) }
    }

    /// A failed system call and its `errno`.
    struct SystemFailure: Error {
        let call: String
        let code: Int32
    }

    /// Errors that pass by themselves: no route while an interface is down
    /// or coming back, an interface address not yet assigned, or a local
    /// port still held by a socket on its way out.
    static func isRetryable(_ code: Int32) -> Bool {
        [EADDRINUSE, EADDRNOTAVAIL, ENETUNREACH, EHOSTUNREACH, ENETDOWN, EHOSTDOWN].contains(code)
    }

    // MARK: Opening

    /// Creates a UDP socket, binds it when a local port is given, and
    /// connects it to the radio. Never blocks: a UDP `connect()` only sets
    /// the peer and checks that the kernel has a route.
    static func connect(
        to remote: in_addr, port: UInt16, localAddress: in_addr?, localPort: UInt16?
    ) -> Result<IcomLANDescriptor, SystemFailure> {
        let raw = socket(AF_INET, SOCK_DGRAM, 0)
        guard raw >= 0 else { return .failure(SystemFailure(call: "socket", code: errno)) }
        // Owns the descriptor from here; its deinit closes it on every failure path.
        let socket = IcomLANDescriptor(raw)
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)

        // Hamlib `8ba7f6ba7`: a send to a vanished peer must not raise SIGPIPE.
        var enabled: Int32 = 1
        guard setsockopt(raw, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            return .failure(SystemFailure(call: "setsockopt(SO_NOSIGPIPE)", code: errno))
        }
        var guardInterval = timeval(tv_sec: 0, tv_usec: 100_000)
        _ = setsockopt(raw, SOL_SOCKET, SO_RCVTIMEO, &guardInterval, socklen_t(MemoryLayout<timeval>.size))

        if let localPort {
            // Lets a specific interface address be bound while another socket
            // holds the port on the wildcard address; never two sockets on the
            // same address and port (that would take SO_REUSEPORT).
            _ = setsockopt(raw, SOL_SOCKET, SO_REUSEADDR, &enabled, socklen_t(MemoryLayout<Int32>.size))
            var local = address(localAddress ?? in_addr(s_addr: INADDR_ANY.bigEndian), port: localPort)
            let bound = withUnsafePointer(to: &local) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(raw, $0, size) }
            }
            guard bound == 0 else { return .failure(SystemFailure(call: "bind", code: errno)) }
        }

        var peer = address(remote, port: port)
        let connected = withUnsafePointer(to: &peer) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(raw, $0, size) }
        }
        guard connected == 0 else { return .failure(SystemFailure(call: "connect", code: errno)) }
        return .success(socket)
    }

    private static func address(_ host: in_addr, port: UInt16) -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr = host
        return address
    }

    /// The local address and port the kernel chose for the route to the radio.
    var localAddress: (port: UInt16, octets: (UInt8, UInt8, UInt8, UInt8)) {
        var address = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }
        let host = UInt32(bigEndian: address.sin_addr.s_addr)
        return (UInt16(bigEndian: address.sin_port),
                (UInt8(host >> 24), UInt8((host >> 16) & 0xff), UInt8((host >> 8) & 0xff), UInt8(host & 0xff)))
    }

    /// An IPv4 address for `host`: a dotted literal directly, a name through
    /// `getaddrinfo` on its own thread, abandoned at `deadline`.
    static func resolve(_ host: String, before deadline: ContinuousClock.Instant) async throws -> in_addr {
        var literal = in_addr()
        if inet_pton(AF_INET, host, &literal) == 1 { return literal }

        let once = IcomLANOnce()
        let result: in_addr? = try await withThrowingTaskGroup(of: in_addr?.self) { group in
            group.addTask {
                // Cancelling resumes at once: the group waits for every
                // child, and `getaddrinfo` cannot be interrupted.
                let box = IcomLANResumeBox()
                return await withTaskCancellationHandler {
                    await withCheckedContinuation { (resume: CheckedContinuation<in_addr?, Never>) in
                        box.set(resume)
                        Thread.detachNewThread {
                            let address = lookUp(host)
                            if once.take() { box.resume(address) }
                        }
                        if Task.isCancelled, once.take() { box.resume(nil) }
                    }
                } onCancel: {
                    if once.take() { box.resume(nil) }
                }
            }
            group.addTask {
                try? await Task.sleep(until: deadline, clock: .continuous)
                return nil
            }
            defer { group.cancelAll() }
            // The first to finish wins; a lookup still running is left to end by itself.
            let first = try await group.next() ?? nil
            if first == nil, ContinuousClock.now >= deadline {
                throw IcomLANSocket.OpenFailure(
                    error: IcomLANError.handshakeTimeout(step: "socket"), detail: "resolve: timed out")
            }
            return first
        }
        guard let result else {
            throw IcomLANSocket.OpenFailure(error: IcomLANError.invalidHost(host), detail: "resolve: no IPv4 address")
        }
        return result
    }

    private static func lookUp(_ host: String) -> in_addr? {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0, let list else { return nil }
        defer { freeaddrinfo(list) }
        guard let address = list.pointee.ai_addr, list.pointee.ai_family == AF_INET else { return nil }
        return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
    }

    // MARK: Traffic

    /// Starts the thread that receives datagrams until the socket is closed,
    /// then releases the descriptor and finishes the stream.
    ///
    /// A receive error does not end the stream, as it does not end Hamlib's
    /// receive loop (`icom_network_session_recv_timeout`,
    /// `network_session.c:517-563` at `ba5c3640c`). Momentary shortages
    /// (`EAGAIN`, `EINTR`, `ENOBUFS`) are ignored
    /// (`icom_network_session_error_is_transient`, `:421`). Any other error,
    /// such as `ECONNREFUSED` from an ICMP port-unreachable on the connected
    /// socket, or `ENETDOWN` / `EHOSTUNREACH` while a cable is out, is
    /// reported once (``IcomLANSocket/Event/receiveError(_:)``) until the next
    /// datagram arrives, as `icom_network_session_note_error` keeps only the
    /// first error since the last packet (`:431-448`), and followed by a
    /// 10 ms pause (`ICOM_NETWORK_SESSION_RECV_ERROR_PAUSE_MS`, `:136`) so a
    /// socket that fails every time cannot spin. The session decides when
    /// silence has lasted too long (IcomLANSession+Health).
    ///
    /// Before v1.7.0 any such error ended the stream for good, so a cable
    /// pulled and put back within the liveness timeout still lost the
    /// session. Only errors that mean the descriptor itself is unusable
    /// (``isUnusableDescriptor(_:)``) still end it; they cannot clear.
    func startReading(role: IcomLAN.SocketRole, into continuation: AsyncStream<IcomLANSocket.Event>.Continuation) {
        lock.lock()
        events = continuation
        lock.unlock()
        let thread = Thread { [self] in
            var buffer = [UInt8](repeating: 0, count: 65_536)
            var failing = false
            while !isClosed {
                let count = buffer.withUnsafeMutableBytes { recv(descriptor, $0.baseAddress, $0.count, 0) }
                if count > 0 {
                    failing = false
                    noteQueued()
                    continuation.yield(.packet(Array(buffer[0..<count])))
                    continue
                }
                // Zero: an empty datagram, or the shutdown from `close()`.
                if count == 0 { continue }
                let code = errno
                if Self.isTransient(code) { continue }
                if Self.isUnusableDescriptor(code) { break }
                if !failing {
                    failing = true
                    continuation.yield(.receiveError(code))
                }
                usleep(Self.receiveErrorPause)
            }
            release()
            continuation.finish()
        }
        thread.name = "IcomLAN.\(role)"
        thread.start()
    }

    /// Hamlib's `ICOM_NETWORK_SESSION_RECV_ERROR_PAUSE_MS`, in microseconds.
    static let receiveErrorPause: useconds_t = 10_000

    /// A momentary shortage that passes by itself (Hamlib
    /// `icom_network_session_error_is_transient`, `network_session.c:421`).
    static func isTransient(_ code: Int32) -> Bool {
        [EAGAIN, EWOULDBLOCK, EINTR, ENOBUFS].contains(code)
    }

    /// Errors that say the descriptor is not a usable socket at all, so no
    /// later `recv` can succeed. Hamlib's loop would pause and retry these
    /// until its liveness timeout too; ending the stream gets there without
    /// the wait. The reader owns the descriptor until it exits, so none of
    /// these is expected.
    static func isUnusableDescriptor(_ code: Int32) -> Bool {
        [EBADF, ENOTSOCK, EFAULT, EINVAL].contains(code)
    }

    private var isClosed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return closed
    }

    private func release() {
        lock.lock()
        defer { lock.unlock() }
        closed = true
        guard !released else { return }
        released = true
        Darwin.close(descriptor)
    }

    /// Sends one datagram. A failure is reported on the event stream as
    /// ``IcomLANSocket/Event/sendError(_:)``, as Hamlib's
    /// `icom_network_session_send_raw` notes it against the socket
    /// (`network_session.c:452-469` at `ba5c3640c`): momentary shortages are
    /// ignored (`:440`), and a short send counts as an error with code 0
    /// (`:466-467`).
    ///
    /// - Returns: The failure's code (`errno`, or 0 for a short send) when the
    ///   send failed and the failure is reported, so a CI-V command can fail at
    ///   once as Hamlib's `icom_network_civ_send` does (`network_session.c:2616-2620`);
    ///   `nil` when the datagram went out, the failure was momentary, or the
    ///   socket is closed.
    @discardableResult
    func send(_ bytes: [UInt8]) -> Int32? {
        lock.lock()
        guard !closed else { lock.unlock(); return nil }
        let sent = bytes.withUnsafeBytes { Darwin.send(descriptor, $0.baseAddress, $0.count, 0) }
        let code = sent < 0 ? errno : 0
        let events = events
        lock.unlock()
        guard sent != bytes.count, !Self.isTransient(code) else { return nil }
        events?.yield(.sendError(code))
        return code
    }

    // MARK: Backlog

    /// How many datagrams the reader has yielded that the session has not
    /// handled yet: received, but waiting on a task that may be stalled.
    var unhandledPackets: Int {
        lock.lock()
        defer { lock.unlock() }
        return unhandled
    }

    /// The session has handled one yielded datagram.
    func packetHandled() {
        lock.lock()
        defer { lock.unlock() }
        unhandled = max(0, unhandled - 1)
    }

    private func noteQueued() {
        lock.lock()
        defer { lock.unlock() }
        unhandled += 1
    }

    /// Marks the socket closed and wakes the reader, which releases it.
    func close() {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return }
        closed = true
        if !released { _ = shutdown(descriptor, SHUT_RDWR) }
    }
}

/// Lets exactly one of several racing completions resume a continuation.
final class IcomLANOnce: @unchecked Sendable {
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

/// Holds a continuation that a cancellation handler may resume before the
/// lookup thread does; ``IcomLANOnce`` decides which of them gets to.
final class IcomLANResumeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<in_addr?, Never>?
    private var early: in_addr??

    func set(_ continuation: CheckedContinuation<in_addr?, Never>) {
        lock.lock()
        defer { lock.unlock() }
        if let early { continuation.resume(returning: early) } else { self.continuation = continuation }
    }

    func resume(_ value: in_addr?) {
        lock.lock()
        defer { lock.unlock() }
        if let continuation {
            continuation.resume(returning: value)
            self.continuation = nil
        } else {
            early = .some(value)
        }
    }
}
