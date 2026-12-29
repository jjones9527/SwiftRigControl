import Foundation

// Icom LAN protocol, layer 2: the session over three UDP sockets.
//
// Behaviour and timings follow Hamlib `rigs/icom/network_session.c` at
// upstream `bdd8272` (copyright (c) 2026 Mikael Nousiainen OH3BHX,
// LGPL-2.1-or-later), reimplemented as an actor; see IcomLANPacket.swift for
// provenance. The session is split across files: this one holds the lifecycle
// and sending, `+Handshake` the connect stages, `+Receive` the inbound path
// (sequence tracking, retransmit answers, CI-V frames) and `+Health` the
// keepalive, retransmit requests, liveness and auto-reconnect.

/// Timing knobs. Production values follow Hamlib; tests shorten them.
struct IcomLANTiming: Sendable {
    /// Tries per handshake request before giving up (`ICOM_NETWORK_SESSION_HANDSHAKE_TRIES`).
    var handshakeAttempts = 20
    /// Wait per try (`ICOM_NETWORK_SESSION_HANDSHAKE_TIMEOUT_MS`).
    var handshakeTimeout: Duration = .milliseconds(500)
    /// Idle packet on each live socket (`..._IDLE_MS`).
    var idleInterval: Duration = .milliseconds(100)
    /// Ping on the control and CI-V sockets (`..._PING_MS`).
    var pingInterval: Duration = .milliseconds(500)
    /// Token renewal on the control socket (`..._TOKEN_RENEW_MS`).
    var tokenRenewal: Duration = .seconds(60)
    /// Time left for the radio to request retransmits of the teardown packets
    /// (`..._DISCONNECT_GRACE_MS`).
    var disconnectGrace: Duration = .milliseconds(300)
    /// Stale CI-V frames are discarded until the stream is quiet this long
    /// (`..._CIV_DRAIN_QUIET_MS`), for at most `civDrainTotal` (`..._TOTAL_MS`).
    var civDrainQuiet: Duration = .milliseconds(50)
    var civDrainTotal: Duration = .milliseconds(250)
    /// How often the keepalive loop wakes.
    var tick: Duration = .milliseconds(25)
    /// A missing sequence is asked for again after this long (`..._RETRANSMIT_MS`).
    var retransmitInterval: Duration = .milliseconds(100)
    /// The shortest liveness timeout honoured (`ICOM_NETWORK_MIN_LIVENESS_MS`).
    var minimumLiveness: Duration = .seconds(1)
    /// Auto-reconnect backoff: starts here, doubles, stops at the maximum
    /// (`..._RECONNECT_MIN_MS`, `..._RECONNECT_MAX_MS`).
    var reconnectInitial: Duration = .seconds(1)
    var reconnectMaximum: Duration = .seconds(30)
    /// How long after a reconnect unkey an ACK or NAK is still taken as its
    /// answer and kept from the application (see ``PendingUnkeyAnswer``).
    ///
    /// One second: twice the 500 ms Hamlib allows any handshake reply on this
    /// link (`ICOM_NETWORK_SESSION_HANDSHAKE_TIMEOUT_MS`), and long enough for
    /// the CI-V stream's own loss recovery (a gap is asked for again every
    /// 100 ms, four tries) to bring a lost unkey or answer through. Not a
    /// Hamlib value: Hamlib sends no unkey on reconnect. Kept short because a
    /// radio that never answers the unkey would otherwise cost the
    /// application's next ACK, and that ACK may be its PTT.
    var unkeyAnswerWindow: Duration = .seconds(1)
}

/// A reconnect unkey still waiting for its ACK or NAK.
///
/// CI-V answers carry no tag, but the radio answers in order and the unkey
/// went first, so the first ACK or NAK from the radio to us after it is
/// normally its answer. If the radio never answers (the unkey or the answer
/// lost for good), the first ACK or NAK is instead the answer to the
/// application's next command, and nothing on the wire tells the two apart.
/// So the claim lasts only ``IcomLANTiming/unkeyAnswerWindow``: inside it a
/// late answer is dropped rather than read as the next reply; after it every
/// ACK and NAK goes to the application.
struct PendingUnkeyAnswer: Sendable, Equatable {
    var radio: UInt8
    var controller: UInt8
    /// After this, the claim no longer holds.
    var expires: ContinuousClock.Instant

    /// Whether the claim has lapsed at `now`.
    func hasExpired(at now: ContinuousClock.Instant) -> Bool { now >= expires }

    /// Whether `frame` is an ACK or NAK from the radio to the controller that
    /// sent the unkey.
    func isAnswer(_ frame: [UInt8]) -> Bool {
        frame.count == 6 && frame[2] == controller && frame[3] == radio
            && (frame[4] == CIVFrame.ack || frame[4] == CIVFrame.nak)
    }
}

/// What the session knows about the radio it selected.
struct IcomLANRadioInfo: Sendable, Equatable {
    var name: String
    var civAddress: UInt8
    var baudRate: UInt32
    var usesMAC: Bool
    var transmitAudioAvailable: Bool
}

actor IcomLANSession {
    enum State: Sendable, Equatable {
        case idle, connecting, connected
        /// Detected as lost; with auto-reconnect off this stays until `disconnect()`.
        case lost(IcomLANError.LossReason)
        /// Lost, and the background task is bringing the session back.
        case reconnecting(IcomLANError.LossReason)
        case closed
    }

    /// What the receive path has noticed on a socket.
    struct Statistics: Sendable, Equatable {
        var duplicates = 0
        var resyncs = 0
        var retransmitRequests = 0
        var retransmitsAnswered = 0
    }

    /// Per-socket protocol state.
    struct Channel {
        let socket: IcomLANSocket
        var localID: UInt32
        var remoteID: UInt32 = 0
        /// Tracked data packets are numbered from 1; the radio expects the
        /// first (login) at sequence 1.
        var sendSequence: UInt16 = 1
        /// Pings, idles and control packets carry their own counter.
        var untrackedSequence: UInt16 = 0
        var lastHeard: ContinuousClock.Instant
        var replay = IcomLANTransmitReplayBuffer()
        var reader: Task<Void, Never>?
        /// The radio's own numbering, to spot gaps and drop copies.
        var rx = IcomLANReceiveGapTracker()
        /// The socket reported a receive or send error since its last packet,
        /// or its stream ended.
        var failed = false
        /// The first error's code since the last packet (`errno`, 0 for a
        /// short send), `nil` when only the stream's end was noted.
        var failureCode: Int32?
        var lastIdle = ContinuousClock.now
        var lastPing = ContinuousClock.now
    }

    struct Waiter {
        let id: Int
        let role: IcomLAN.SocketRole
        let accept: @Sendable ([UInt8], IcomLAN.PacketKind) -> Bool
        let continuation: CheckedContinuation<[UInt8]?, Never>
        var timeout: Task<Void, Never>?
    }

    let configuration: IcomLANConfiguration
    let timing: IcomLANTiming
    /// The name the radio definition expects the server to advertise.
    let expectedRadioName: String
    /// The CI-V address of the radio definition, checked against the advertised one.
    let configuredCIVAddress: UInt8

    var state: State = .idle
    /// Background reconnect in progress, if any.
    var reconnectTask: Task<Void, Never>?
    /// Sessions re-established since `connect()`.
    var reconnectCount = 0
    /// The most recent background reconnect attempts, oldest first (see
    /// ``IcomLANTransport/reconnectAttempts``).
    var reconnectAttempts: [IcomLANReconnectAttempt] = []
    /// The system error behind the last socket that would not open (for
    /// example `control connect: Network is unreachable (51)`), cleared when
    /// a handshake starts. Appended to a failed reconnect attempt's reason.
    var socketFailureDetail: String?
    /// True while stale CI-V frames are being drained after a (re)connect.
    var draining = false
    /// Set by `disconnect()` during `connect()`: the handshake stops retrying
    /// instead of running each remaining step to its timeout.
    var connectAbandoned = false
    /// The last PTT command (`1C 00 nn`) asked of this session, kept so a
    /// reconnect can unkey a radio left keyed by the lost link.
    var lastPTT: (keyed: Bool, unkeyFrame: [UInt8], at: ContinuousClock.Instant)?
    /// When the radio was last heard on CI-V before the session was lost.
    var lastHeardBeforeLoss: ContinuousClock.Instant?
    /// Unkeys sent by a reconnect (see ``unkeyAfterReconnectIfNeeded()``).
    var unkeysAfterReconnect = 0
    /// A reconnect unkey whose ACK or NAK has not arrived yet. Until it
    /// expires, the first such answer is taken as the unkey's and not
    /// delivered as a reply (see `receiveCIV`).
    var pendingUnkeyAnswer: PendingUnkeyAnswer?
    /// Answers to a reconnect unkey that arrived after the reconnect had
    /// finished and were dropped, for tests and diagnostics.
    var lateUnkeyAnswersDropped = 0
    /// Unkey answer claims that lapsed unanswered, for tests and diagnostics.
    var unkeyAnswerClaimsExpired = 0
    /// Per-socket receive statistics, for tests and diagnostics.
    var statistics: [IcomLAN.SocketRole: Statistics] = [:]
    private(set) var radio: IcomLANRadioInfo?

    var channels: [IcomLAN.SocketRole: Channel] = [:]
    var keepalive: Task<Void, Never>?
    var waiters: [Waiter] = []
    var nextWaiterID = 0

    // Handshake products.
    var token: UInt32 = 0
    var tokenRequest: UInt16 = 0x1234
    var authInnerSequence: UInt16 = 0x30
    var radioIdentity: [UInt8] = []
    var radioName = ""
    var civSendSequence: UInt16 = 0
    var lastTokenRenewal = ContinuousClock.now

    // CI-V frames from the radio, oldest first (a full queue drops the oldest).
    var frames: [[UInt8]] = []
    var frameWaiter: (continuation: CheckedContinuation<[UInt8]?, Never>, id: Int, timeout: Task<Void, Never>?)?
    /// The frame waiter whose deadline passed with CI-V datagrams received
    /// but not yet handled, and how many of them are left
    /// (``frameWaiterDeadline(_:grace:)``).
    var overdueFrameWaiter: (id: Int, packetsLeft: Int)?
    static let frameQueueLimit = 32

    init(
        configuration: IcomLANConfiguration, expectedRadioName: String, configuredCIVAddress: UInt8,
        timing: IcomLANTiming = IcomLANTiming()
    ) {
        self.configuration = configuration
        self.expectedRadioName = expectedRadioName
        self.configuredCIVAddress = configuredCIVAddress
        self.timing = timing
    }

    // MARK: - Lifecycle

    /// Runs the full handshake and brings the CI-V stream up.
    func connect() async throws {
        guard state == .idle || state == .closed else { return }
        state = .connecting
        connectAbandoned = false
        do {
            try await handshake()
            state = .connected
            await discardStaleFrames()
        } catch {
            await abortConnect()
            state = .idle
            throw error
        }
    }

    /// Ends the session as Hamlib does: close the CI-V stream, give the token
    /// back, leave time for the radio to ask for retransmits of those packets,
    /// then disconnect each socket. A session that is lost skips the wait.
    func disconnect() async {
        guard state != .idle, state != .closed else { return }
        if state == .connecting { connectAbandoned = true }
        if let task = reconnectTask {
            // Let a background reconnect unwind first: it may be mid-handshake
            // and would otherwise add sockets after this teardown.
            task.cancel()
            await task.value
            reconnectTask = nil
        }
        let wasLost: Bool
        switch state {
        case .lost, .reconnecting: wasLost = true
        default: wasLost = false
        }
        await closeStreams(graceful: !wasLost)
        teardown()
        state = .closed
    }

    /// The close sequence: CI-V stream close, token remove, then (when the
    /// link is believed good) a grace period for the radio to ask for
    /// retransmits of those packets, and a disconnect on each socket.
    func closeStreams(graceful: Bool) async {
        if channels[.civ] != nil {
            // The close carries send sequence 0, not the running CI-V counter
            // (`icom_network_session_send_stream_close`, `network_session.c:2955`);
            // found by the differential against Hamlib.
            let close = IcomLANPacket.openClose(
                magic: 0x00, sendSequence: 0, sequence: nextSequence(.civ),
                localID: id(.civ), remoteID: remote(.civ))
            sendTracked(close, on: .civ)
        }
        if token != 0 { sendTokenRemove() }
        if graceful { try? await Task.sleep(for: timing.disconnectGrace) }
        for role in [IcomLAN.SocketRole.audio, .civ, .control] {
            await sendDisconnect(on: role)
        }
    }

    func teardown() {
        keepalive?.cancel()
        keepalive = nil
        for role in channels.keys {
            channels[role]?.reader?.cancel()
            channels[role]?.socket.close()
        }
        channels.removeAll()
        for waiter in waiters {
            waiter.timeout?.cancel()
            waiter.continuation.resume(returning: nil)
        }
        waiters.removeAll()
        if let waiter = frameWaiter {
            waiter.timeout?.cancel()
            waiter.continuation.resume(returning: nil)
            frameWaiter = nil
        }
        frames.removeAll()
        pendingUnkeyAnswer = nil
        token = 0
        civSendSequence = 0
    }

    /// A connect that fails part-way gives back what the radio already granted:
    /// otherwise it holds the half-open session's slot and refuses the next
    /// attempts for about 20 seconds.
    func abortConnect() async {
        if channels[.control] != nil {
            if token != 0 {
                sendTokenRemove()
                try? await Task.sleep(for: timing.disconnectGrace)
            }
            await sendDisconnect(on: .control)
        }
        teardown()
    }

    /// Sends the disconnect packet and waits until it has left, so closing the
    /// socket cannot discard it.
    func sendDisconnect(on role: IcomLAN.SocketRole) async {
        guard let socket = channels[role]?.socket else { return }
        await socket.sendAndWait(
            IcomLANPacket.control(.disconnect, sequence: 0, localID: id(role), remoteID: remote(role)))
    }

    // MARK: - CI-V

    /// Sends one complete CI-V frame to the radio.
    ///
    /// Fails at once when the send fails or the CI-V socket has an error
    /// pending since its last packet, after sending the frame and keeping it
    /// for a retransmit request, as Hamlib's `icom_network_civ_send`
    /// (`network_session.c:2616-2620`, `:475-479` at `ba5c3640c`). Until
    /// 2026-12-28 the command waited out its reply timeout.
    ///
    /// - Throws: ``RigError/serialPortError(_:)`` naming the socket error
    ///   (rigctld `RPRT -6`, Hamlib `-RIG_EIO`), as the serial and TCP
    ///   transports report a failed write; or ``requireConnected()``'s errors.
    func sendFrame(_ frame: [UInt8]) throws {
        notePTT(frame)
        try requireConnected()
        if let code = try sendFrameUnchecked(frame) {
            throw Self.civSocketError(code)
        }
        if let channel = channels[.civ], channel.failed { throw Self.civSocketError(channel.failureCode) }
    }

    /// The error a CI-V command fails with when its socket fails.
    static func civSocketError(_ code: Int32?) -> RigError {
        guard let code else { return .serialPortError("Icom LAN CI-V socket failed") }
        return .serialPortError("Icom LAN CI-V socket error: \(code == 0 ? "short send" : String(cString: strerror(code))) (\(code))")
    }

    /// Records a PTT command (`FE FE <radio> <controller> 1C 00 nn FD`), sent
    /// or refused, for ``unkeyAfterReconnectIfNeeded()``.
    private func notePTT(_ frame: [UInt8]) {
        guard frame.count == 8, frame[4] == 0x1c, frame[5] == 0x00 else { return }
        var unkey = frame
        unkey[6] = 0x00
        lastPTT = (keyed: frame[6] != 0x00, unkeyFrame: unkey, at: .now)
    }

    /// Sends a CI-V frame without checking the session state.
    ///
    /// - Returns: The send's failure code (``IcomLANSocket/send(_:)``), or
    ///   `nil` when it went out.
    @discardableResult
    func sendFrameUnchecked(_ frame: [UInt8]) throws -> Int32? {
        let sendSequence = civSendSequence
        civSendSequence &+= 1
        let packet = try IcomLANPacket.civ(
            frame: frame, reply: 0xc1, sendSequence: sendSequence, sequence: nextSequence(.civ),
            localID: id(.civ), remoteID: remote(.civ))
        return sendTracked(packet, on: .civ)
    }

    /// The next CI-V frame from the radio, or nil on timeout or when the
    /// session ended. Frames are delivered whole, one per packet.
    ///
    /// With `cancellable`, cancelling the task also ends the wait with nil.
    /// No frame is lost: a frame that arrives after the waiter is gone is
    /// queued for the next call.
    func nextFrame(timeout: Duration, cancellable: Bool = false) async -> [UInt8]? {
        if !frames.isEmpty { return frames.removeFirst() }
        guard isServing, frameWaiter == nil else { return nil }
        nextWaiterID += 1
        let waiterID = nextWaiterID
        guard cancellable else { return await parkFrameWaiter(waiterID, timeout: timeout) }
        return await withTaskCancellationHandler {
            await parkFrameWaiter(waiterID, timeout: timeout, cancellable: true)
        } onCancel: {
            Task { await self.expireFrameWaiter(waiterID) }
        }
    }

    private func parkFrameWaiter(_ waiterID: Int, timeout: Duration, cancellable: Bool = false) async -> [UInt8]? {
        await withCheckedContinuation { continuation in
            let timer = Task { [weak self] in
                try? await Task.sleep(for: timeout)
                if !Task.isCancelled { await self?.frameWaiterDeadline(waiterID, grace: timeout) }
            }
            frameWaiter = (continuation, waiterID, timer)
            // Cancelled before it parked: the handler's hop may have run first.
            if cancellable, Task.isCancelled { expireFrameWaiter(waiterID) }
        }
    }

    func expireFrameWaiter(_ id: Int) {
        guard let waiter = frameWaiter, waiter.id == id else { return }
        frameWaiter = nil
        overdueFrameWaiter = nil
        waiter.timeout?.cancel()
        waiter.continuation.resume(returning: nil)
    }

    /// Whether frames can still arrive and callers should wait for them.
    var isServing: Bool {
        switch state {
        case .connected, .connecting: return true
        case .lost(let reason): return reason != .peerDisconnected
        case .reconnecting: return draining
        default: return false
        }
    }

    func discardFrames() {
        frames.removeAll()
    }

    func requireConnected() throws {
        switch state {
        case .connected: return
        case .lost(let reason):
            // Silence alone keeps timing out, as Hamlib does, so a brief hiccup
            // cannot break control of a radio that comes back; only a radio
            // that ended the session fails at once.
            if reason == .peerDisconnected { throw IcomLANError.sessionLost(reason: reason) }
        case .reconnecting(let reason): throw IcomLANError.sessionLost(reason: reason)
        default: throw RigError.notConnected
        }
    }

    // MARK: - Sending

    func id(_ role: IcomLAN.SocketRole) -> UInt32 { channels[role]?.localID ?? 0 }
    func remote(_ role: IcomLAN.SocketRole) -> UInt32 { channels[role]?.remoteID ?? 0 }

    /// The next tracked sequence on a socket.
    func nextSequence(_ role: IcomLAN.SocketRole) -> UInt16 {
        guard var channel = channels[role] else { return 0 }
        let sequence = channel.sendSequence
        channel.sendSequence &+= 1
        channels[role] = channel
        return sequence
    }

    /// Sends a data packet and keeps it for retransmit requests.
    @discardableResult
    func sendTracked(_ packet: [UInt8], on role: IcomLAN.SocketRole) -> Int32? {
        guard var channel = channels[role] else { return nil }
        channel.replay.add(sequence: packet.le16(0x06), packet: packet, now: nowMilliseconds())
        channels[role] = channel
        guard let code = channel.socket.send(packet) else { return nil }
        // Noted at once, not only when the event stream delivers it.
        receiveFailed(role, localID: channel.localID, code: code)
        return code
    }

    func sendUntracked(_ packet: [UInt8], on role: IcomLAN.SocketRole) {
        channels[role]?.socket.send(packet)
    }

    /// A bare control packet (idle, probe, ready, disconnect): untracked, sequence 0.
    func sendControl(_ control: IcomLAN.Control, on role: IcomLAN.SocketRole) {
        sendUntracked(
            IcomLANPacket.control(control, sequence: 0, localID: id(role), remoteID: remote(role)), on: role)
    }

    func sendTokenRemove() {
        let packet = IcomLANPacket.token(
            request: .remove, innerSequence: authInnerSequence, tokenRequest: tokenRequest, token: token,
            authID: nil, sequence: nextSequence(.control), localID: id(.control), remoteID: remote(.control))
        authInnerSequence &+= 1
        sendTracked(packet, on: .control)
    }

    let epoch = ContinuousClock.now

    /// Milliseconds on a monotonic clock, for the replay buffer's ages and ping timestamps.
    func nowMilliseconds() -> Int64 {
        let elapsed = (ContinuousClock.now - epoch).components
        return elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000
    }

    func setRadio(_ info: IcomLANRadioInfo) { radio = info }

    func addChannel(_ role: IcomLAN.SocketRole, _ channel: Channel) { channels[role] = channel }
}
