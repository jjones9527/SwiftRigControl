import Foundation

extension IcomCIVProtocol {

    /// Receives a CI-V frame from the radio, skipping echoes
    /// and unsolicited async broadcasts.
    ///
    /// Icom radios in transceive mode emit unsolicited "async"
    /// frames (frequency change, mode change, spectrum-scope
    /// data) on the same CI-V bus used for CAT command replies.
    /// If we return one of those to the caller, set-then-ACK
    /// operations like `setPTT` see `isAck == false` and throw
    /// `.commandFailed` even though the CAT write succeeded —
    /// macwinlink-releases#66 (IC-7100 field report) was
    /// exactly this bug in the wild.
    ///
    /// Matches Hamlib `rigs/icom/frame.c:216-236` (skip
    /// `icom_is_async_frame` and re-read).  The retry budget is
    /// capped at ``asyncFrameSkipBudget`` per receive so a
    /// mis-behaving bus can't stall the transaction; each
    /// individual read still honors ``responseTimeout``.
    internal func receiveFrame() async throws -> CIVFrame {
        var skipsRemaining = Self.asyncFrameSkipBudget
        var collisionRetries = 0
        var echoPending = commandSet.echoesCommands && !echoSeenForLastSend
        // Unsolicited frames past the skip budget are still skipped until
        // this deadline: with scope data on, an IC-7300 sends 11 frames a
        // sweep over USB (one header and 475 points in 50s), more than the
        // budget, and returning one as the reply would fail the command.
        let clock = ContinuousClock()
        let asyncDeadline = clock.now.advanced(by: .seconds(responseTimeout))
        while true {
            // Starts from any unfinished frame the idle reader left
            // (`IcomCIVProtocol+IdleReader.swift`).
            let data = try await nextIncomingFrame()

            // `FC` is the CI-V collision byte. No data byte can be 0xFC, so any
            // appearance ends the frame as a collision, as `read_icom_frame`
            // does (`frame.c:699`, `734` at `ba5c3640c`). In its echo stage Hamlib
            // resends, up to 20 times at 500 ms (`frame.c:379-393`; the IC-746
            // answers FC while it tunes). A collision in the reply stage is
            // -RIG_EBUSBUSY (`frame.c:560-563`), which is `.busy` here, with
            // no resend.
            //
            // Hamlib runs the echo stage only while `serial_USB_echo_off` is 0
            // (`frame.c:303`), which it learns from the link: it starts at -1
            // (`icom.c:681`, echo stage skipped), and is set to 0 only when an
            // echo is actually read (`frame.c:455-459`, `icom.c:747-750`). So
            // a definition that declares an echo is not enough: on a link
            // that has not echoed (USB with echo off, LAN), an FC is the reply
            // stage and is busy at once. `linkEchoes` is that learned state.
            // Divergence: Hamlib resets the flag to 1 at the start of every
            // reply stage (`frame.c:445`), so on an echoing link it runs the
            // echo stage on alternate commands only; here it runs on every
            // command once the link has echoed.
            //
            // Divergence from Hamlib: when an unkey is queued, the resends stop
            // and the command fails as busy, so the unkey is not held for up to
            // 10 s behind them (pre-v1.5.0 review I1).
            if data.contains(0xFC) {
                guard echoPending, linkEchoes == true, let resend = lastSentFrame,
                      collisionRetries < Self.collisionRetryBudget,
                      await !transactionGate.unkeyWaiting else {
                    throw RigError.busy
                }
                collisionRetries += 1
                try await CATTransactionGate.pause(for: collisionRetryDelay)
                try await sendFrame(resend)
                continue
            }

            let frame = try CIVFrame.parse(
                Self.restoringSinglePreamble(
                    data, echoOf: echoPending ? lastSentFrame : nil,
                    controller: commandSet.controllerAddress)
            )

            // Skip our own command echo (radios like IC-7100
            // echo every command on the bus before their reply).
            if commandSet.echoesCommands && frame.isEcho {
                echoPending = false
                echoSeenForLastSend = true
                noteLinkEchoes(true)
                if skipsRemaining > 0 {
                    skipsRemaining -= 1
                    continue
                } else {
                    // Ran out of skip budget — return whatever we
                    // just read so the caller's isAck check runs
                    // (and produces a proper error) instead of
                    // hanging forever.
                    return frame
                }
            }

            // Skip unsolicited async broadcasts (transceive,
            // spectrum scope). Hamlib's icom_process_async_frame
            // updates its cache with these; our callback updates the
            // controller's cache/events while retaining wire ownership.
            if frame.isUnsolicitedAsync {
                if frame.isSpectrumScopeData {
                    ingestScopeData(frame)
                } else {
                    await asyncFrameHandler?(frame)
                }
                if skipsRemaining > 0 {
                    skipsRemaining -= 1
                    continue
                } else if clock.now < asyncDeadline {
                    continue
                } else {
                    return frame
                }
            }

            // A reply is an ACK/NAK, or carries the command we sent. Any other
            // data frame is a late reply to an earlier command or one meant for
            // another controller; skip it and read on (`frame.c:438-454`,
            // upstream `4a9adfd`). Through v1.4.1 it was returned, so every
            // later reply was read one frame behind.
            if let sent = lastSentFrame, Self.isStrayReply(frame, after: sent) {
                if skipsRemaining > 0 {
                    skipsRemaining -= 1
                    continue
                }
                return frame
            }

            // The reply came without the echo first: this link does not echo.
            if echoPending { noteLinkEchoes(false) }
            return frame
        }
    }

    /// True when `frame` is a data frame that does not answer `sent`.
    ///
    /// Hamlib's rule (`icom_frame_matches_cmd`, `frame.c:124-151`): a frame
    /// longer than an ACK whose first byte is not ACK, NAK or collision must
    /// start with the command byte sent and the first subcommand byte, when
    /// there is one. Menu numbers and data are not compared.
    static func isStrayReply(_ frame: CIVFrame, after sent: CIVFrame) -> Bool {
        let body = frame.command + frame.data
        guard body.count >= 2, ![CIVFrame.ack, CIVFrame.nak, 0xFC].contains(body[0]) else { return false }
        let expected = Array(sent.command.prefix(2))
        return !body.starts(with: expected)
    }

    /// Maximum number of echo/async frames `receiveFrame` will
    /// skip before returning whatever it just read (letting the
    /// caller's isAck check surface the error). Unsolicited frames
    /// past it are still skipped until one `responseTimeout` has
    /// passed since the receive began.  Hamlib does not
    /// bound this explicitly — each read is bounded by the port
    /// timeout instead.  We use an explicit cap so a mis-behaving
    /// bus can't stall a transaction indefinitely at the actor
    /// level.
    ///
    /// Chosen conservatively: one command-echo (some radios) +
    /// several async broadcasts in flight (freq change + mode
    /// change + spectrum scope tick) fits comfortably within 8.
    private static let asyncFrameSkipBudget = 8
}
