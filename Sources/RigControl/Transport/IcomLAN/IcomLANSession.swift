import Foundation

// Icom LAN protocol, layer 2: the session over three UDP sockets.
//
// Behaviour and timings follow Hamlib `rigs/icom/network_session.c` at
// upstream `bdd8272` (copyright (c) 2026 Mikael Nousiainen OH3BHX,
// LGPL-2.1-or-later), reimplemented as an actor; see IcomLANPacket.swift for
// provenance. This slice (7b) covers the happy path: handshake, keepalive,
// the CI-V tunnel and teardown. Loss detection beyond a peer disconnect,
// duplicate and gap handling and auto-reconnect are slice 7c.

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
        case lost(IcomLANError.LossReason)
        case closed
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
        var lastIdle = ContinuousClock.now
        var lastPing = ContinuousClock.now
    }

    private struct Waiter {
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

    private(set) var state: State = .idle
    private(set) var radio: IcomLANRadioInfo?

    var channels: [IcomLAN.SocketRole: Channel] = [:]
    private var keepalive: Task<Void, Never>?
    private var waiters: [Waiter] = []
    private var nextWaiterID = 0

    // Handshake products.
    var token: UInt32 = 0
    var tokenRequest: UInt16 = 0x1234
    var authInnerSequence: UInt16 = 0x30
    var radioIdentity: [UInt8] = []
    var radioName = ""
    var civSendSequence: UInt16 = 0
    private var lastTokenRenewal = ContinuousClock.now

    // CI-V frames from the radio, oldest first (a full queue drops the oldest).
    private var frames: [[UInt8]] = []
    private var frameWaiter: (continuation: CheckedContinuation<[UInt8]?, Never>, id: Int, timeout: Task<Void, Never>?)?
    private static let frameQueueLimit = 32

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
        let wasLost: Bool
        if case .lost = state { wasLost = true } else { wasLost = false }
        if channels[.civ] != nil {
            let close = IcomLANPacket.openClose(
                magic: 0x00, sendSequence: civSendSequence, sequence: nextSequence(.civ),
                localID: id(.civ), remoteID: remote(.civ))
            sendTracked(close, on: .civ)
        }
        if token != 0 { sendTokenRemove() }
        if !wasLost { try? await Task.sleep(for: timing.disconnectGrace) }
        for role in [IcomLAN.SocketRole.audio, .civ, .control] {
            await sendDisconnect(on: role)
        }
        teardown()
        state = .closed
    }

    private func teardown() {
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
        token = 0
    }

    /// A connect that fails part-way gives back what the radio already granted:
    /// otherwise it holds the half-open session's slot and refuses the next
    /// attempts for about 20 seconds.
    private func abortConnect() async {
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
    private func sendDisconnect(on role: IcomLAN.SocketRole) async {
        guard let socket = channels[role]?.socket else { return }
        await socket.sendAndWait(
            IcomLANPacket.control(.disconnect, sequence: 0, localID: id(role), remoteID: remote(role)))
    }

    // MARK: - CI-V

    /// Sends one complete CI-V frame to the radio.
    func sendFrame(_ frame: [UInt8]) throws {
        try requireConnected()
        let sendSequence = civSendSequence
        civSendSequence &+= 1
        let packet = try IcomLANPacket.civ(
            frame: frame, reply: 0xc1, sendSequence: sendSequence, sequence: nextSequence(.civ),
            localID: id(.civ), remoteID: remote(.civ))
        sendTracked(packet, on: .civ)
    }

    /// The next CI-V frame from the radio, or nil on timeout or when the
    /// session ended. Frames are delivered whole, one per packet.
    func nextFrame(timeout: Duration) async -> [UInt8]? {
        if !frames.isEmpty { return frames.removeFirst() }
        guard state == .connected || state == .connecting, frameWaiter == nil else { return nil }
        nextWaiterID += 1
        let waiterID = nextWaiterID
        return await withCheckedContinuation { continuation in
            let timer = Task { [weak self] in
                try? await Task.sleep(for: timeout)
                if !Task.isCancelled { await self?.expireFrameWaiter(waiterID) }
            }
            frameWaiter = (continuation, waiterID, timer)
        }
    }

    private func expireFrameWaiter(_ id: Int) {
        guard let waiter = frameWaiter, waiter.id == id else { return }
        frameWaiter = nil
        waiter.continuation.resume(returning: nil)
    }

    func discardFrames() {
        frames.removeAll()
    }

    func requireConnected() throws {
        switch state {
        case .connected: return
        case .lost(let reason): throw IcomLANError.sessionLost(reason: reason)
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
    func sendTracked(_ packet: [UInt8], on role: IcomLAN.SocketRole) {
        guard var channel = channels[role] else { return }
        channel.replay.add(sequence: packet.le16(0x06), packet: packet, now: nowMilliseconds())
        channels[role] = channel
        channel.socket.send(packet)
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

    private let epoch = ContinuousClock.now

    /// Milliseconds on a monotonic clock, for the replay buffer's ages and ping timestamps.
    func nowMilliseconds() -> Int64 {
        let elapsed = (ContinuousClock.now - epoch).components
        return elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000
    }

    // MARK: - Receiving

    /// Starts the single consumer of a socket's datagrams.
    func startReader(_ role: IcomLAN.SocketRole) {
        guard let channel = channels[role] else { return }
        channels[role]?.reader = Task { [weak self] in
            for await packet in channel.socket.packets {
                guard let self else { return }
                await self.receive(packet, on: role)
            }
        }
    }

    /// Waits for a packet on `role` that `accept` approves, or `timeout`.
    ///
    /// The caller sends its request and calls this without an intervening
    /// suspension, so the reply cannot arrive before the waiter is registered
    /// (the actor does not run `receive` in between). Anything that does not
    /// match is dropped, as Hamlib drops handshake noise.
    func awaitPacket(
        _ role: IcomLAN.SocketRole, timeout: Duration,
        accept: @escaping @Sendable ([UInt8], IcomLAN.PacketKind) -> Bool
    ) async -> [UInt8]? {
        nextWaiterID += 1
        let waiterID = nextWaiterID
        return await withCheckedContinuation { continuation in
            let timer = Task { [weak self] in
                try? await Task.sleep(for: timeout)
                if !Task.isCancelled { await self?.expireWaiter(waiterID) }
            }
            waiters.append(Waiter(
                id: waiterID, role: role, accept: accept, continuation: continuation, timeout: timer))
        }
    }

    private func expireWaiter(_ id: Int) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(returning: nil)
    }

    private func receive(_ packet: [UInt8], on role: IcomLAN.SocketRole) {
        guard var channel = channels[role] else { return }
        let kind = IcomLANPacket.classify(packet, role: role)
        channel.lastHeard = ContinuousClock.now
        // The radio's connection id is learned from the first packet it sends.
        if channel.remoteID == 0, let header = try? IcomLANPacket.parseHeader(packet) {
            channel.remoteID = header.localID
        }
        channels[role] = channel

        switch kind {
        case .ping:
            if packet.count >= IcomLAN.civHeaderLength, packet[0x10] == 0x00 {
                var reply = packet
                reply[0x10] = 0x01
                reply.putBE32(channel.localID, at: 0x08)
                reply.putBE32(channel.remoteID, at: 0x0c)
                channel.socket.send(reply)
            }
            return
        case .retransmit:
            answerRetransmit(packet, on: role)
            return
        default:
            break
        }

        if let index = waiters.firstIndex(where: { $0.role == role && $0.accept(packet, kind) }) {
            let waiter = waiters.remove(at: index)
            waiter.timeout?.cancel()
            waiter.continuation.resume(returning: packet)
            return
        }

        if role == .civ, kind == .civ {
            receiveCIV(packet)
        } else if role == .control, kind == .status, let status = try? IcomLANPacket.parseStatus(packet),
                  status.disconnect, state == .connected {
            // Unsolicited status with the disconnect flag: the radio is ending
            // the session, usually because another client has taken it.
            markLost(.peerDisconnected)
        }
    }

    /// Replays packets the radio asked for; sequences no longer held are
    /// answered with an idle of that sequence, as wfview does, because the
    /// radio holds back what follows a missing sequence until it has it.
    private func answerRetransmit(_ packet: [UInt8], on role: IcomLAN.SocketRole) {
        guard let channel = channels[role] else { return }
        let entryCount = packet.count > IcomLAN.headerLength ? (packet.count - IcomLAN.headerLength) / 4 : 0
        var ranges: [(UInt16, UInt16)] = []
        if entryCount == 0 {
            let sequence = packet.le16(0x06)
            ranges.append((sequence, sequence))
        } else {
            for index in 0..<entryCount {
                let offset = IcomLAN.headerLength + index * 4
                ranges.append((packet.le16(offset), packet.le16(offset + 2)))
            }
        }
        for (first, last) in ranges {
            let held = channel.replay.packets(from: first, through: last)
            let end = held.first.map { $0.le16(0x06) } ?? last &+ 1
            var sequence = first
            // Stop at the next sequence to send: nothing from there on was sent.
            while sequence != end, Int16(bitPattern: channel.sendSequence &- sequence) > 0 {
                channel.socket.send(IcomLANPacket.control(
                    .idle, sequence: sequence, localID: channel.localID, remoteID: channel.remoteID))
                sequence &+= 1
            }
            for replay in held { channel.socket.send(replay) }
        }
    }

    private func receiveCIV(_ packet: [UInt8]) {
        guard let civ = try? IcomLANPacket.parseCIV(packet) else { return }
        var frame = civ.frame
        // The radio sometimes drops the second preamble byte; restore it so the
        // address check below is reliable (`icom_network_session_civ_handle_frame`).
        if frame.count >= 2, frame[0] == 0xfe, frame[1] != 0xfe { frame.insert(0xfe, at: 0) }
        // The radio echoes our own commands back, addressed to itself
        // (FE FE <radio> <controller> ...); only responses and unsolicited
        // frames reach the transaction layer.
        if frame.count >= 3, let radio, frame[2] == radio.civAddress { return }

        if let waiter = frameWaiter {
            frameWaiter = nil
            waiter.timeout?.cancel()
            waiter.continuation.resume(returning: frame)
            return
        }
        if frames.count >= Self.frameQueueLimit { frames.removeFirst() }
        frames.append(frame)
    }

    func markLost(_ reason: IcomLANError.LossReason) {
        guard state == .connected else { return }
        state = .lost(reason)
        if let waiter = frameWaiter {
            frameWaiter = nil
            waiter.timeout?.cancel()
            waiter.continuation.resume(returning: nil)
        }
    }

    func setRadio(_ info: IcomLANRadioInfo) { radio = info }

    func addChannel(_ role: IcomLAN.SocketRole, _ channel: Channel) { channels[role] = channel }

    // MARK: - Keepalive

    /// Idles (100 ms) and pings (500 ms) on the control and CI-V sockets and
    /// the 60-second token renewal. The radio drops a session that stops pinging.
    func startKeepalive() {
        guard keepalive == nil else { return }
        keepalive = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.keepaliveTick()
                try? await Task.sleep(for: self.timing.tick)
            }
        }
    }

    private func keepaliveTick() {
        let now = ContinuousClock.now
        for role in [IcomLAN.SocketRole.control, .civ] {
            guard var channel = channels[role] else { continue }
            if now - channel.lastIdle >= timing.idleInterval {
                channel.lastIdle = now
                channels[role] = channel
                sendControl(.idle, on: role)
            }
            if now - channel.lastPing >= timing.pingInterval {
                channel.lastPing = now
                let sequence = channel.untrackedSequence
                channel.untrackedSequence &+= 1
                channels[role] = channel
                sendUntracked(
                    IcomLANPacket.ping(
                        reply: 0, timeMilliseconds: UInt32(truncatingIfNeeded: nowMilliseconds()),
                        sequence: sequence, localID: channel.localID, remoteID: channel.remoteID),
                    on: role)
            }
        }
        for role in channels.keys { channels[role]?.replay.purge(now: nowMilliseconds(), age: 10_000) }
        if state == .connected, now - lastTokenRenewal >= timing.tokenRenewal {
            lastTokenRenewal = now
            let packet = IcomLANPacket.token(
                request: .renew, innerSequence: authInnerSequence, tokenRequest: tokenRequest, token: token,
                authID: radioIdentity, sequence: nextSequence(.control), localID: id(.control),
                remoteID: remote(.control))
            authInnerSequence &+= 1
            sendTracked(packet, on: .control)
        }
    }

    /// Discards CI-V frames the radio flushes when the stream opens: left over
    /// from the previous client, a stale NAK among them would be taken as the
    /// reply to this session's first command.
    private func discardStaleFrames() async {
        let deadline = ContinuousClock.now.advanced(by: timing.civDrainTotal)
        while ContinuousClock.now < deadline {
            guard await nextFrame(timeout: timing.civDrainQuiet) != nil else { break }
        }
    }
}
