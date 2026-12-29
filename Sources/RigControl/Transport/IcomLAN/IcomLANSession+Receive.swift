import Foundation

// The inbound path: one reader task per socket feeds `receive`, which answers
// pings and retransmit requests, drops copies and notes gaps (the sequence
// tracker), hands handshake replies to whoever is waiting for them, and
// delivers CI-V frames. Order follows Hamlib's `icom_network_session_rx_common`
// then `track_rx` (`network_session.c:941`, `594`, upstream `bdd8272`).

extension IcomLANSession {
    /// Starts the single consumer of a socket's datagrams.
    func startReader(_ role: IcomLAN.SocketRole) {
        guard let channel = channels[role] else { return }
        channels[role]?.reader = Task { [weak self] in
            for await event in channel.socket.events {
                guard let self else { return }
                await self.handle(event, on: role, socket: channel.socket, localID: channel.localID)
            }
            // The stream also ends when teardown cancels this task; only an
            // end the socket caused is a failure.
            if !Task.isCancelled { await self?.receiveFailed(role, localID: channel.localID) }
        }
    }

    /// Handles one event from `socket`, the socket of `role` when its reader
    /// started.
    func handle(_ event: IcomLANSocket.Event, on role: IcomLAN.SocketRole, socket: IcomLANSocket, localID: UInt32) {
        switch event {
        case .packet(let packet):
            socket.packetHandled()
            receive(packet, on: role)
            if role == .civ { countOverdueFramePacket() }
        case .receiveError(let code), .sendError(let code):
            // Hamlib notes send and receive failures alike
            // (`icom_network_session_note_error`, `network_session.c:435`,
            // from `send_raw` at `:466` and the receive at `:552`).
            receiveFailed(role, localID: localID, code: code)
        }
    }

    /// Notes a send or receive error on `role`, or the end of its stream. The
    /// error alone ends nothing: it names the cause if silence follows
    /// (`checkLiveness`), and the next packet clears it, as Hamlib's
    /// `error_since_ms` (`network_session.c:431-448`, cleared at `:1009`).
    ///
    /// - Parameter code: The error's code; the first since the last packet
    ///   is kept, as Hamlib keeps the first error (`:431-448`).
    func receiveFailed(_ role: IcomLAN.SocketRole, localID: UInt32, code: Int32? = nil) {
        guard let channel = channels[role], channel.localID == localID else { return }
        if !channel.failed { channels[role]?.failureCode = code }
        channels[role]?.failed = true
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

    /// The frame waiter's timer. Datagrams the reader thread had already
    /// received but the session had not yet handled are taken first: the
    /// waiter stays parked until that many more CI-V packets have been
    /// handled, or one more `grace` passes. On a loaded Mac the reader task
    /// can be stalled past a read's whole timeout with the reply received;
    /// timing out then left it for the next command, the clock-before-buffer
    /// flaw fixed in `IOKitSerialPort`. Hamlib's network session waits with
    /// `select(2)` (`icom_network_session_recv_timeout`,
    /// `network_session.c:517-563` at `ba5c3640c`), which reports a packet
    /// that arrived during a stall.
    func frameWaiterDeadline(_ id: Int, grace: Duration) {
        guard let waiter = frameWaiter, waiter.id == id else { return }
        let backlog = channels[.civ]?.socket.unhandledPackets ?? 0
        guard backlog > 0 else { return expireFrameWaiter(id) }
        overdueFrameWaiter = (id: id, packetsLeft: backlog)
        frameWaiter?.timeout = Task { [weak self] in
            try? await Task.sleep(for: grace)
            if !Task.isCancelled { await self?.expireFrameWaiter(id) }
        }
    }

    /// Counts a handled CI-V packet against an overdue frame waiter, ending
    /// the wait once every packet received before its deadline is handled.
    private func countOverdueFramePacket() {
        guard let overdue = overdueFrameWaiter else { return }
        guard let waiter = frameWaiter, waiter.id == overdue.id else {
            overdueFrameWaiter = nil
            return
        }
        if overdue.packetsLeft <= 1 {
            expireFrameWaiter(overdue.id)
        } else {
            overdueFrameWaiter = (id: overdue.id, packetsLeft: overdue.packetsLeft - 1)
        }
    }

    private func expireWaiter(_ id: Int) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(returning: nil)
    }

    func receive(_ packet: [UInt8], on role: IcomLAN.SocketRole) {
        guard var channel = channels[role] else { return }
        let kind = IcomLANPacket.classify(packet, role: role)
        // Anything from the radio proves the socket alive, except a ping on
        // the CI-V socket: a radio that has given up the CI-V stream still
        // answers those, and it sends idles while it serves it
        // (`network_session.c:951-957`).
        if !(role == .civ && kind == .ping) { channel.lastHeard = .now }
        // Any packet clears an earlier receive error (`network_session.c:1009`).
        channel.failed = false
        channel.failureCode = nil
        // The radio's connection id is learned from the first packet it sends.
        if channel.remoteID == 0, let header = try? IcomLANPacket.parseHeader(packet) {
            channel.remoteID = header.localID
        }

        switch kind {
        case .ping:
            channels[role] = channel
            if packet.count >= IcomLAN.civHeaderLength, packet[0x10] == 0x00 {
                var reply = packet
                reply[0x10] = 0x01
                reply.putBE32(channel.localID, at: 0x08)
                reply.putBE32(channel.remoteID, at: 0x0c)
                channel.socket.send(reply)
            }
            return
        case .retransmit:
            channels[role] = channel
            answerRetransmit(packet, on: role)
            return
        default:
            break
        }

        // Every tracked packet is noted, idles included: the radio numbers
        // them in the same sequence as its frames, and skipping them would
        // leave a false gap for each.
        let result = track(packet, in: &channel)
        channels[role] = channel
        if result == .duplicate {
            statistics[role, default: Statistics()].duplicates += 1
            return
        }
        if result == .resync { statistics[role, default: Statistics()].resyncs += 1 }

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

    /// Feeds a data packet's sequence to the channel's tracker (`track_rx`,
    /// `network_session.c:594`). Only tracked data packets count; bare control
    /// opcodes and pings are always new. A data packet addressed to another
    /// client is a duplicate.
    private func track(_ packet: [UInt8], in channel: inout Channel) -> IcomLANReceiveResult {
        guard packet.count >= IcomLAN.headerLength,
              packet.le16(0x04) == IcomLAN.PacketType.data.rawValue else { return .new }
        // Not of this stream: the receiver (0x0c) is another client. A radio
        // still holding a previous client's stream sends one of its packets
        // and, asked for the gap below it, replays that stream; taken as
        // recovered, those replays made the new stream's packets look like
        // copies (`network_session.c:640-650` at 814b01163, upstream
        // `5e30a4cdb`). Dropped before they are noted.
        guard packet.be32(0x0c) == channel.localID else { return .duplicate }
        let sequence = packet.le16(0x06)
        // Sequence 0 is the radio's first tracked packet on a stream, but it is
        // also what untracked packets carry. Track it only where the numbering
        // can be at 0 (a stream's start, or across a wrap), and never drop one
        // as a copy.
        if sequence == 0, channel.rx.started,
           channel.rx.lastSequence >= UInt16(IcomLAN.missingFlushThreshold),
           channel.rx.lastSequence <= 0xffff - UInt16(IcomLAN.missingFlushThreshold) {
            return .new
        }
        let now = nowMilliseconds()
        var result = channel.rx.observe(sequence: sequence, now: now)
        if sequence == 0, result == .duplicate { return .new }
        if result == .resync {
            // Too many gaps, a jump far past the replay window, or the radio
            // numbering from scratch: the missing set can no longer be
            // recovered, so start again here rather than asking forever.
            channel.rx.reset()
            _ = channel.rx.observe(sequence: sequence, now: now)
            result = .resync
        }
        return result
    }

    /// Replays packets the radio asked for; sequences no longer held are
    /// answered with an idle of that sequence, as wfview does, because the
    /// radio holds back what follows a missing sequence until it has it.
    ///
    /// At most ``IcomLAN/sequenceWindow`` distinct sequences are answered per
    /// request, and a sequence asked for twice is sent once. Hamlib answers
    /// every range in full (`network_session.c:841-905`, `8fbfedd`), so one
    /// malformed or spoofed request could make it send millions of packets on
    /// this actor (pre-v1.5.0 review I3). A radio's own requests fall well
    /// inside the window: only the last 256 packets are held to replay.
    private func answerRetransmit(_ packet: [UInt8], on role: IcomLAN.SocketRole) {
        guard let channel = channels[role] else { return }
        statistics[role, default: Statistics()].retransmitsAnswered += 1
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
        var budget = IcomLAN.sequenceWindow
        var answered = Set<UInt16>()
        requests: for (first, last) in ranges {
            let held = channel.replay.packets(from: first, through: last)
            let end = held.first.map { $0.le16(0x06) } ?? last &+ 1
            var sequence = first
            // Stop at the next sequence to send: nothing from there on was sent.
            while sequence != end, Int16(bitPattern: channel.sendSequence &- sequence) > 0 {
                if answered.insert(sequence).inserted {
                    guard budget > 0 else { break requests }
                    budget -= 1
                    channel.socket.send(IcomLANPacket.control(
                        .idle, sequence: sequence, localID: channel.localID, remoteID: channel.remoteID))
                }
                sequence &+= 1
            }
            for replay in held where answered.insert(replay.le16(0x06)).inserted {
                guard budget > 0 else { break requests }
                budget -= 1
                channel.socket.send(replay)
            }
        }
    }

    /// Whether `frame` is claimed as the answer to the reconnect unkey at
    /// `now`. Clears the claim when it is answered or has lapsed.
    func takesUnkeyAnswer(_ frame: [UInt8], now: ContinuousClock.Instant) -> Bool {
        guard let pending = pendingUnkeyAnswer else { return false }
        if pending.hasExpired(at: now) {
            pendingUnkeyAnswer = nil
            unkeyAnswerClaimsExpired += 1
            return false
        }
        guard pending.isAnswer(frame) else { return false }
        pendingUnkeyAnswer = nil
        return true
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

        // The first ACK or NAK after the reconnect unkey normally answers it
        // (CI-V radios answer in order, and the unkey went first). Inside the
        // claim's window it is not a reply to the application; only the
        // reconnect's own wait (`awaitUnkeyAnswer`) sees it, to stop waiting.
        // After the window the claim is dropped unused, so a radio that never
        // answered cannot cost the application an ACK (its PTT, say) later.
        if takesUnkeyAnswer(frame, now: .now) {
            guard draining, let waiter = frameWaiter else {
                if !draining { lateUnkeyAnswersDropped += 1 }
                return
            }
            frameWaiter = nil
            waiter.timeout?.cancel()
            waiter.continuation.resume(returning: frame)
            return
        }

        if let waiter = frameWaiter {
            frameWaiter = nil
            waiter.timeout?.cancel()
            waiter.continuation.resume(returning: frame)
            return
        }
        if frames.count >= Self.frameQueueLimit { frames.removeFirst() }
        frames.append(frame)
    }
}
