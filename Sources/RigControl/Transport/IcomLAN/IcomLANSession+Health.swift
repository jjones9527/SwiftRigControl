import Foundation

// Keeping the session alive and noticing when it is not: idles, pings and
// token renewal, retransmit requests for gaps in the radio's numbering,
// per-socket liveness, and the opt-in background reconnect. Values and
// behaviour follow Hamlib `network_session.c` (upstream `bdd8272`):
// control thread `1059`, `check_health` `1007`, reconnect thread `3066`.

extension IcomLANSession {
    /// Starts the loop that idles (100 ms) and pings (500 ms) on the control
    /// and CI-V sockets, renews the token every 60 s, asks for lost packets
    /// again and checks liveness. The radio drops a session that stops pinging.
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
        let nowMs = nowMilliseconds()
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
                        reply: 0, timeMilliseconds: UInt32(truncatingIfNeeded: nowMs),
                        sequence: sequence, localID: channel.localID, remoteID: channel.remoteID),
                    on: role)
            }
            requestRetransmits(on: role, nowMs: nowMs)
        }
        for role in channels.keys { channels[role]?.replay.purge(now: nowMs, age: 10_000) }
        if state == .connected, now - lastTokenRenewal >= timing.tokenRenewal {
            lastTokenRenewal = now
            let packet = IcomLANPacket.token(
                request: .renew, innerSequence: authInnerSequence, tokenRequest: tokenRequest, token: token,
                authID: radioIdentity, sequence: nextSequence(.control), localID: id(.control),
                remoteID: remote(.control))
            authInnerSequence &+= 1
            sendTracked(packet, on: .control)
        }
        checkLiveness(now: now)
    }

    /// Asks again for sequences the radio sent that never arrived: each every
    /// 100 ms, at most four times (`icom_network_session_request_retransmits`).
    /// Asking the radio is the only recovery for its own lost replies; resending
    /// our request would not help, as it has already received that sequence.
    private func requestRetransmits(on role: IcomLAN.SocketRole, nowMs: Int64) {
        guard var channel = channels[role] else { return }
        let due = channel.rx.due(now: nowMs, period: Int64(timing.retransmitInterval.milliseconds))
        guard !due.isEmpty else { return }
        channels[role] = channel
        if let packet = try? IcomLANPacket.retransmitRequest(
            sequences: due, localID: channel.localID, remoteID: channel.remoteID) {
            statistics[role, default: Statistics()].retransmitRequests += 1
            sendUntracked(packet, on: role)
        }
    }

    // MARK: Liveness

    /// Declares the session lost when a socket has heard nothing for the
    /// liveness timeout. Each socket is judged on its own, because traffic on
    /// one says nothing about another. A socket error alone never ends the
    /// session (a path that fails for a moment must be ridden out); it only
    /// names the cause when silence follows it.
    private func checkLiveness(now: ContinuousClock.Instant) {
        guard let configured = configuration.livenessTimeout else { return }
        let limit = min(max(configured, timing.minimumLiveness), .seconds(60))
        let roles = [IcomLAN.SocketRole.control, .civ].filter { channels[$0] != nil }
        let silent = roles.filter { now - channels[$0]!.lastHeard > limit }

        switch state {
        case .connected:
            guard !silent.isEmpty else { return }
            // Several sockets usually go quiet together; report the one that
            // also has an error, since that says more than plain silence.
            let failing = silent.contains { channels[$0]!.failed }
            markLost(failing ? .socketError : .linkTimeout)
        case .lost(let reason) where reason != .peerDisconnected:
            // Not auto-reconnecting, and the radio is being heard again: the
            // link only hiccuped. (Hamlib leaves its flag set; this one is
            // cleared so the reported state is not stale.)
            if silent.isEmpty, !roles.contains(where: { channels[$0]!.failed }) { state = .connected }
        default:
            break
        }
    }

    /// Ends the session as lost. With auto-reconnect the background task takes
    /// over; without it the state is kept and the reason stays readable.
    func markLost(_ reason: IcomLANError.LossReason) {
        guard state == .connected else { return }
        lastHeardBeforeLoss = channels[.civ]?.lastHeard
        if configuration.autoReconnect {
            state = .reconnecting(reason)
            reconnectTask = Task { [weak self] in await self?.reconnectLoop() }
        } else {
            state = .lost(reason)
        }
        // Callers waiting for a frame fail now only where the loss fails fast.
        if !isServing, let waiter = frameWaiter {
            frameWaiter = nil
            waiter.timeout?.cancel()
            waiter.continuation.resume(returning: nil)
        }
    }

    // MARK: Reconnect

    /// Retries the whole handshake with a growing delay (1, 2, 4, 8, 16, then
    /// 30 s) until it works or the session is closed. Streams other than CI-V
    /// are not re-attached: the new session has fresh sequence numbers and
    /// possibly different ports.
    private func reconnectLoop() async {
        var delay = timing.reconnectInitial
        while !Task.isCancelled {
            try? await Task.sleep(for: delay)
            if Task.isCancelled { return }
            // A dead link gets no grace period; give the radio back what we can.
            await closeStreams(graceful: false)
            teardown()
            let started = Date()
            let clock = ContinuousClock.now
            do {
                try await handshake()
                draining = true
                if try unkeyAfterReconnectIfNeeded() != nil {
                    await awaitUnkeyAnswer()
                }
                await discardStaleFrames()
                draining = false
                if Task.isCancelled { await abortConnect(); return }
                lastTokenRenewal = .now
                recordReconnectAttempt(started: started, duration: .now - clock, failure: nil)
                reconnectCount += 1
                reconnectTask = nil
                state = .connected
                return
            } catch {
                draining = false
                let reason = String(describing: error)
                recordReconnectAttempt(
                    started: started, duration: .now - clock,
                    failure: socketFailureDetail.map { "\(reason) [\($0)]" } ?? reason)
                await abortConnect()
                delay = min(delay * 2, timing.reconnectMaximum)
            }
        }
    }

    /// Unkeys the radio first thing after a reconnect if the lost link may
    /// have left it keyed (pre-v1.5.0 review I5): the last PTT command was a
    /// key, or it was an unkey sent after the radio was last heard (so it may
    /// never have arrived, or was refused while the session was down). The
    /// application's own retry would fail or time out while the link was
    /// down, and nothing else re-sends it. Key again to resume transmitting.
    ///
    /// The radio's answer must not be taken as the reply to the application's
    /// next command. The reconnect waits a while for it
    /// (``awaitUnkeyAnswer()``) before the stale-frame drain, and a later
    /// answer is still dropped on arrival for up to
    /// ``IcomLANTiming/unkeyAnswerWindow`` after the unkey
    /// (``PendingUnkeyAnswer``).
    /// Whether the radio unkeys by itself when its control link is lost is
    /// not verified; this does not rely on it.
    ///
    /// - Returns: The unkey frame sent, or nil if none was needed.
    @discardableResult
    func unkeyAfterReconnectIfNeeded() throws -> [UInt8]? {
        guard let ptt = lastPTT else { return nil }
        let unheard = lastHeardBeforeLoss.map { ptt.at >= $0 } ?? true
        guard ptt.keyed || unheard else { return nil }
        try sendFrameUnchecked(ptt.unkeyFrame)
        pendingUnkeyAnswer = PendingUnkeyAnswer(
            radio: ptt.unkeyFrame[2], controller: ptt.unkeyFrame[3],
            expires: .now + timing.unkeyAnswerWindow)
        lastPTT = (keyed: false, unkeyFrame: ptt.unkeyFrame, at: .now)
        unkeysAfterReconnect += 1
        return ptt.unkeyFrame
    }

    /// Discards frames until the answer to the reconnect unkey arrives, or one
    /// handshake timeout passes.
    ///
    /// The stale-frame drain alone stops after `civDrainQuiet` without a
    /// frame, and a radio may take longer to answer the unkey. Waiting here
    /// keeps the usual case inside the reconnect. An answer later than this
    /// wait, but inside ``IcomLANTiming/unkeyAnswerWindow``, is still not
    /// delivered: `receiveCIV` drops it. Before that, a late answer was read
    /// as the reply to the application's next command (an `FB` where a
    /// frequency was expected; CI run 51191406566).
    func awaitUnkeyAnswer() async {
        let deadline = ContinuousClock.now.advanced(by: timing.handshakeTimeout)
        while pendingUnkeyAnswer != nil {
            let remaining = deadline - ContinuousClock.now
            guard remaining > .zero, await nextFrame(timeout: remaining) != nil else { return }
        }
    }

    /// Discards CI-V frames the radio flushes when the stream opens: left over
    /// from the previous client, a stale NAK among them would be taken as the
    /// reply to this session's first command.
    func discardStaleFrames() async {
        let deadline = ContinuousClock.now.advanced(by: timing.civDrainTotal)
        while ContinuousClock.now < deadline {
            guard await nextFrame(timeout: timing.civDrainQuiet) != nil else { break }
        }
    }
}

extension Duration {
    /// Whole milliseconds.
    var milliseconds: Int64 {
        let parts = components
        return parts.seconds * 1000 + parts.attoseconds / 1_000_000_000_000_000
    }
}
