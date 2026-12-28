import Foundation
import Network

/// TCP-backed ``SerialTransport`` that talks to a remote CAT endpoint.
///
/// Used for three distinct scenarios:
///
/// 1. **Flex SmartSDR native API** — port 4992, using
///    ``FlexSmartSDRProtocol`` and one of the slice A–H definitions.
/// 2. **Configured CAT bridges** — including SmartSDR CAT and other
///    network-exposed emulation endpoints.
/// 3. **Remote rigctld bridging** — connect to another machine's
///    `rigctld` (or another SwiftRigControl instance's
///    ``RigControlServer``) and drive it as if it were a local
///    serial port.
///
/// The transport is a byte-stream — the underlying ``CATProtocol``
/// implementations do not know whether their bytes come from a USB
/// serial port or a TCP socket. Any text-based protocol that
/// terminates frames with `;` (Kenwood/Yaesu/Elecraft) or `\r`
/// (TH-D72) works without modification.
///
/// > Hamlib precedent: this is the Swift analogue of Hamlib's
/// > `RIG_PORT_NETWORK`. Hamlib's `flex6xxx.c` declares
/// > `.port_type = RIG_PORT_NETWORK` and reuses the Kenwood text
/// > command set unchanged.
public actor TCPSerialTransport: SerialTransport {

    // MARK: - Configuration

    /// Host to connect to (hostname, IPv4, or IPv6 literal).
    public let host: String

    /// TCP port. Flex SmartSDR uses 4992; Hamlib's `rigctld` defaults
    /// to 4532.
    public let port: UInt16

    /// How long to wait for ``open()`` before throwing.
    public let connectTimeout: TimeInterval

    // MARK: - State

    private var connection: NWConnection?
    private var openState: Bool = false

    /// Buffer of bytes the remote has sent that we have not yet
    /// handed back through ``read(timeout:)`` / ``readUntil(terminator:timeout:)``.
    private var receiveBuffer: Data = Data()

    /// Test hook: how many received bytes wait in ``receiveBuffer``.
    var bufferedByteCount: Int { receiveBuffer.count }

    /// Continuations parked in ``read(timeout:)`` /
    /// ``readUntil(terminator:timeout:)`` waiting for bytes to arrive
    /// or for a terminator to land. Each waiter holds a predicate
    /// that decides when its continuation is ready to resume.
    private var waiters: [PendingRead] = []

    /// Bytes the connection has delivered that the actor has not taken into
    /// ``receiveBuffer`` yet. The receive callback fills it directly, so a
    /// read timing out can still take a reply that arrived while the task
    /// that would have handed it over was stalled (see `expireWaiter(id:)`).
    /// One inbox per connection: a late callback from a closed connection
    /// fills only its own.
    private var inbox = ReceiveInbox()

    // MARK: - Init

    /// Creates a new TCP transport.
    ///
    /// - Parameters:
    ///   - host: Hostname, IPv4, or IPv6 literal (e.g. `"10.0.1.42"`,
    ///     `"flex-6400.local"`).
    ///   - port: TCP port. Pass `4992` for Flex SmartSDR; `4532` for
    ///     a remote `rigctld`.
    ///   - connectTimeout: Seconds to wait for the initial TCP
    ///     handshake before failing ``open()``. Defaults to 5 s.
    public init(host: String, port: UInt16, connectTimeout: TimeInterval = 5.0) {
        self.host = host
        self.port = port
        self.connectTimeout = connectTimeout
    }

    // MARK: - SerialTransport

    public var isOpen: Bool { openState }

    public func open() async throws {
        guard !openState else { return }

        let host = NWEndpoint.Host(self.host)
        guard let port = NWEndpoint.Port(rawValue: self.port) else {
            throw RigError.serialPortError("Invalid TCP port \(self.port)")
        }

        let params = NWParameters.tcp
        if let tcpOptions = params.defaultProtocolStack.internetProtocol as? NWProtocolTCP.Options {
            tcpOptions.noDelay = true
        }
        let connection = NWConnection(host: host, port: port, using: params)
        self.connection = connection

        // Wait for the connection to reach `.ready` (or fail) before
        // returning. NWConnection's state handler runs on a private
        // queue, so bridge to async via withCheckedThrowingContinuation.
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let deadline = DispatchTime.now() + connectTimeout
            let resumed = ContinuationGuard()
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if resumed.tryResume() {
                        cont.resume()
                    }
                case .failed(let error):
                    if resumed.tryResume() {
                        cont.resume(throwing: RigError.serialPortError(
                            "TCP connect to \(host):\(port) failed: \(error.localizedDescription)"
                        ))
                    }
                case .cancelled:
                    if resumed.tryResume() {
                        cont.resume(throwing: RigError.serialPortError(
                            "TCP connect to \(host):\(port) cancelled before ready"
                        ))
                    }
                default:
                    break
                }
            }
            DispatchQueue.global().asyncAfter(deadline: deadline) {
                if resumed.tryResume() {
                    connection.cancel()
                    cont.resume(throwing: RigError.timeout)
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
        }

        openState = true
        startReceiving(on: connection)
    }

    public func close() async {
        openState = false
        // Cleared first, so the cancelled connection's last callback is ignored.
        let closing = connection
        connection = nil
        closing?.cancel()
        _ = inbox.take()
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            waiter.continuation.resume(throwing: RigError.serialPortError("TCP transport closed"))
        }
        receiveBuffer.removeAll(keepingCapacity: false)
    }

    public func write(_ data: Data) async throws {
        guard openState, let connection else {
            throw RigError.serialPortError("TCP transport is not open")
        }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    cont.resume(throwing: RigError.serialPortError(
                        "TCP write failed: \(error.localizedDescription)"
                    ))
                } else {
                    cont.resume()
                }
            })
        }
    }

    public func read(timeout: TimeInterval) async throws -> Data {
        try checkOpen()
        absorbInbox()
        if !receiveBuffer.isEmpty {
            let data = receiveBuffer
            receiveBuffer.removeAll(keepingCapacity: true)
            return data
        }
        return try await waitForBytes(timeout: timeout) { buffer in
            guard !buffer.isEmpty else { return nil }
            let consumed = buffer
            return (consumed, buffer.count)
        }
    }

    public func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        try await readUntil(terminator: terminator, orAnyOf: [], timeout: timeout)
    }

    /// Reads until `terminator` or any byte in `alternates` arrives, leaving
    /// the bytes after it buffered for the next read.
    ///
    /// - Parameters:
    ///   - terminator: The byte that normally ends a frame.
    ///   - alternates: Further bytes that end the read early.
    ///   - timeout: Maximum time to wait for an ending byte.
    /// - Returns: The bytes read, ending with `terminator` or an alternate.
    /// - Throws: `RigError.timeout` if no ending byte arrives within `timeout`.
    public func readUntil(
        terminator: UInt8, orAnyOf alternates: Set<UInt8>, timeout: TimeInterval
    ) async throws -> Data {
        try checkOpen()
        absorbInbox()
        let isEnd: @Sendable (UInt8) -> Bool = { $0 == terminator || alternates.contains($0) }
        if let idx = receiveBuffer.firstIndex(where: isEnd) {
            let endExclusive = receiveBuffer.index(after: idx)
            let frame = Data(receiveBuffer[..<endExclusive])
            receiveBuffer.removeSubrange(..<endExclusive)
            return frame
        }
        return try await waitForBytes(timeout: timeout) { buffer in
            guard let idx = buffer.firstIndex(where: isEnd) else { return nil }
            let endExclusive = buffer.index(after: idx)
            let frame = Data(buffer[..<endExclusive])
            return (frame, buffer.distance(from: buffer.startIndex, to: endExclusive))
        }
    }

    public func flush() async throws {
        try checkOpen()
        // Bytes already delivered are stale input too.
        absorbInbox()
        receiveBuffer.removeAll(keepingCapacity: true)
    }

    // TCP has no modem control lines; PTT over rigctld / Flex SmartSDR
    // is a data-plane concern (T 1 / T 0 for rigctld, ZZTX / ZZRX for
    // Flex). These are documented no-ops so callers can hold a single
    // `SerialTransport` reference regardless of transport type.
    /// No-op: TCP has no DTR line. Throws only if the transport is closed.
    public func setDTR(_ enabled: Bool) async throws {
        try checkOpen()
    }

    /// No-op: TCP has no RTS line. Throws only if the transport is closed.
    public func setRTS(_ enabled: Bool) async throws {
        try checkOpen()
    }

    // MARK: - Private

    private func checkOpen() throws {
        guard openState else {
            throw RigError.serialPortError("TCP transport is not open")
        }
    }

    /// Keeps one receive outstanding on `connection`, re-armed from its own
    /// callback, so delivered bytes reach ``inbox`` without waiting for a
    /// task to be scheduled. Each delivery then asks the actor to take them.
    private func startReceiving(on connection: NWConnection) {
        let inbox = ReceiveInbox()
        self.inbox = inbox
        Self.receive(on: connection, into: inbox) { [weak self] error in
            Task { await self?.delivered(on: connection, error: error) }
        }
    }

    private static func receive(
        on connection: NWConnection, into inbox: ReceiveInbox,
        notify: @escaping @Sendable ((any Error)?) -> Void
    ) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, isComplete, error in
            if let data, !data.isEmpty { inbox.append(data) }
            if let error {
                notify(error)
            } else if isComplete && (data?.isEmpty ?? true) {
                notify(RigError.serialPortError("Remote closed connection"))
            } else {
                notify(nil)
                receive(on: connection, into: inbox, notify: notify)
            }
        }
    }

    /// Takes what `connection` delivered, then reports its error, if any.
    /// Notifications may run out of order; each takes everything delivered
    /// so far, in arrival order, so bytes cannot be reordered, and the error
    /// comes after the bytes that preceded it.
    private func delivered(on connection: NWConnection, error: (any Error)?) {
        guard connection === self.connection else { return }
        absorbInbox()
        if let error { handleReceiveError(error) }
    }

    /// Moves delivered bytes into ``receiveBuffer`` and serves parked reads.
    private func absorbInbox() {
        let delivered = inbox.take()
        guard !delivered.isEmpty else { return }
        receiveBuffer.append(delivered)
        drainWaiters()
    }

    private func handleReceiveError(_ error: Error) {
        openState = false
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            waiter.continuation.resume(throwing: error)
        }
    }

    /// Run every parked waiter against the current buffer. If a
    /// waiter's predicate returns a non-nil frame, resume it and
    /// strip the consumed bytes from the buffer.
    private func drainWaiters() {
        guard !waiters.isEmpty else { return }
        var i = 0
        while i < waiters.count {
            let waiter = waiters[i]
            if let (frame, consumed) = waiter.predicate(receiveBuffer) {
                receiveBuffer.removeSubrange(receiveBuffer.startIndex ..< receiveBuffer.index(receiveBuffer.startIndex, offsetBy: consumed))
                waiter.timeoutTask?.cancel()
                waiter.continuation.resume(returning: frame)
                waiters.remove(at: i)
            } else {
                i += 1
            }
        }
    }

    /// Parks a read until `predicate` takes a frame from the buffer, or
    /// `timeout` passes.
    ///
    /// Outside a CAT transaction (the Icom idle reader's read), cancelling
    /// the task ends the wait with `CancellationError`, so a queued unkey
    /// does not wait out the read (`CATTransactionGate.onUnkeyQueued`). No
    /// bytes are lost: bytes leave the buffer only when a waiter's predicate
    /// takes them, and a cancelled waiter is removed before it can. Inside a
    /// transaction a read runs to completion, as `CATTransactionGate.pause`
    /// does, so a written command's reply is never left on the port.
    private func waitForBytes(
        timeout: TimeInterval,
        predicate: @escaping @Sendable (Data) -> (Data, Int)?
    ) async throws -> Data {
        let id = UUID()
        guard !CATTransactionGate.inTransaction else {
            return try await parkWaiter(id: id, timeout: timeout, predicate: predicate, cancellable: false)
        }
        return try await withTaskCancellationHandler {
            try await parkWaiter(id: id, timeout: timeout, predicate: predicate, cancellable: true)
        } onCancel: {
            Task { await self.cancelWaiter(id: id) }
        }
    }

    private func parkWaiter(
        id: UUID, timeout: TimeInterval,
        predicate: @escaping @Sendable (Data) -> (Data, Int)?,
        cancellable: Bool
    ) async throws -> Data {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            let timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(max(0, timeout) * 1_000_000_000))
                if !Task.isCancelled {
                    await self?.expireWaiter(id: id)
                }
            }
            waiters.append(PendingRead(
                id: id,
                predicate: predicate,
                continuation: cont,
                timeoutTask: timeoutTask
            ))
            drainWaiters()
            // Cancelled before it parked: the handler's hop may already
            // have run and found no waiter.
            if cancellable, Task.isCancelled { cancelWaiter(id: id) }
        }
    }

    /// Times a parked read out, after taking what has already been
    /// delivered. On a loaded Mac the task that hands bytes over can be
    /// stalled past a read's whole timeout with the reply already received;
    /// timing out then left the reply for the next command, the
    /// clock-before-buffer flaw fixed in `IOKitSerialPort`. Hamlib waits on
    /// the socket with `select(2)` (`port_wait_for_data_direct`,
    /// `iofunc.c:742-758` at `ba5c3640c`), which reports data that arrived
    /// during a stall.
    private func expireWaiter(id: UUID) {
        absorbInbox()
        guard let idx = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: idx)
        waiter.continuation.resume(throwing: RigError.timeout)
    }

    /// Ends a parked read with `CancellationError`, if it is still parked.
    private func cancelWaiter(id: UUID) {
        guard let idx = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: idx)
        waiter.timeoutTask?.cancel()
        waiter.continuation.resume(throwing: CancellationError())
    }

    // MARK: - Test hooks

    /// Test hook: bytes the connection has delivered whose hand-over to the
    /// actor has not run yet, as when the receiving task is stalled.
    func deliverWithoutHandOver(_ data: Data) {
        inbox.append(data)
    }

    /// Test hook: how many reads are parked.
    var parkedReadCount: Int { waiters.count }

    /// Test hook: every parked read's timer fires now.
    func expireParkedReads() {
        for id in waiters.map(\.id) { expireWaiter(id: id) }
    }

    // MARK: - Helper types

    /// Bytes handed over by the connection's callback, which runs off the actor.
    private final class ReceiveInbox: @unchecked Sendable {
        private let lock = NSLock()
        private var bytes = Data()

        func append(_ data: Data) {
            lock.lock()
            defer { lock.unlock() }
            bytes.append(data)
        }

        func take() -> Data {
            lock.lock()
            defer { lock.unlock() }
            let taken = bytes
            bytes = Data()
            return taken
        }
    }

    private struct PendingRead {
        let id: UUID
        let predicate: @Sendable (Data) -> (Data, Int)?
        let continuation: CheckedContinuation<Data, Error>
        let timeoutTask: Task<Void, Never>?
    }

    /// Thread-safe one-shot guard so NWConnection's state callback
    /// (which can fire repeatedly during a single connect attempt)
    /// only resumes the connect continuation once.
    private final class ContinuationGuard: @unchecked Sendable {
        private let lock = NSLock()
        private var fired = false

        func tryResume() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if fired { return false }
            fired = true
            return true
        }
    }
}
