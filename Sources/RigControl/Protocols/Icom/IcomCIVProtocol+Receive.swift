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
    /// Matches Hamlib `rigs/icom/frame.c:344-348` (echo stage) and
    /// `465-469` (reply stage) at `ba5c3640c`: skip `icom_is_async_frame`
    /// and re-read.  The retry budget is
    /// capped at ``asyncFrameSkipBudget`` per receive so a
    /// mis-behaving bus can't stall the transaction; each
    /// individual read still honors ``responseTimeout``.
    ///
    /// This is one try, Hamlib's `icom_one_transaction` after the write;
    /// ``receiveFrame()`` (`IcomCIVProtocol+Exchange.swift`) retries it.
    internal func receiveOneReply() async throws -> CIVFrame {
        var skipsRemaining = Self.asyncFrameSkipBudget
        var collisionRetries = 0
        var echoPending = commandSet.echoesCommands && !echoSeenForLastSend
        // Unsolicited frames past the skip budget are still skipped until
        // this deadline: with scope data on, an IC-7300 sends 11 frames a
        // sweep over USB (one header and 475 points in 50s), more than the
        // budget, and returning one as the reply would fail the command.
        let clock = ContinuousClock()
        let asyncDeadline = clock.now.advanced(by: .seconds(responseTimeout))
        // Hamlib's echo stage runs while `serial_USB_echo_off` is 0
        // (`frame.c:303`); see the collision note below.
        var inEchoStage: Bool { echoPending && linkEchoes == true }
        while true {
            // Starts from any unfinished frame the idle reader left
            // (`IcomCIVProtocol+IdleReader.swift`).
            let data: Data
            do {
                data = try await nextIncomingFrame()
            } catch RigError.timeout where inEchoStage {
                // "Nothing received, CI-V interface is not echoing":
                // -RIG_BUSERROR, which `icom_transaction` does not retry
                // (`frame.c:318-323`, `677`).
                throw IcomExchangeFailure.echoMissing
            }

            // `FC` is the CI-V collision byte. No data byte can be 0xFC, so any
            // appearance ends the frame as a collision; `read_icom_frame` stops
            // at it (`icom_block_end`, `frame.c:699`, `761` at `ba5c3640c`). In
            // its echo stage Hamlib resends, up to 20 times at 500 ms
            // (`frame.c:377-393` at `ba5c3640c`; the IC-746 answers FC while it
            // tunes). A collision in the reply stage is -RIG_BUSBUSY
            // (`frame.c:558-563`), which is `.busy` here, with no resend in
            // this try; `icom_transaction` then retries the whole exchange
            // (`frame.c:671-688`), as ``receiveFrame()`` does, and each retry
            // starts a fresh collision budget, as Hamlib's per-call
            // `collision_retry` does. Worst case on both sides: 4 tries of 21
            // writes at 500 ms, about 40 s; a queued unkey cuts ours short.
            //
            // Reviewed against `icom_one_transaction` at `ba5c3640c` after the
            // exchange retry (commit 5504409); kept, with these divergences:
            // - A jam (`FC FC FC ...`) in the echo stage is resent here. Hamlib
            //   reads each FC as a 1-byte frame, which `icom_frame_matches_cmd`
            //   rejects (`frame.c:352-358`), so it skips it and reads on; its
            //   resend runs only when an echo of at least 5 bytes carrying our
            //   command ends in FC. After a jam the radio drops the command, so
            //   Hamlib times out (-RIG_BUSERROR, not retried); resending is
            //   what its collision code intends.
            // - A bare FC in the reply stage: Hamlib flushes and resends once
            //   at once (`frame.c:493-503`, buf[2] is not our address), then
            //   -RIG_EPROTO is retried. Here it is `.busy`, retried after
            //   100 ms with a flush: the same resend, 100 ms later.
            // - Frames end at FD or FC (`nextIncomingFrame`, 2026-12-25), as
            //   `read_icom_frame` does, so a jam with no frame after it is a
            //   collision at once. Through v1.6.0 we framed on FD only and the
            //   jam was lost when the read timed out: a 1 s timeout before the
            //   exchange retry in the reply stage, and in the echo stage
            //   `echoMissing`, which is not retried. Transports that keep the
            //   default `readUntil(terminator:orAnyOf:timeout:)` (third-party ones)
            //   still end reads at FD only; `IcomLANTransport` overrides it since
            //   2026-12-26, though a jam needs a shared wire and LAN has none.
            //   The rest of the jam (more FC, or the FD of `... FC FD`) is left in the port;
            //   the resend below and the exchange retry flush it first.
            // - Hamlib's serial read timeout is half the model's `timeout`,
            //   read once more on expiry (`timeout_retry` 1, `rig.c:1211-1228`;
            //   `iofunc.c:1194-1211`): about 700 ms on the IC-7100, 1000 ms on
            //   the IC-7600 and IC-9700, per wait for bytes. Here it is
            //   `responseTimeout` (1 s) per frame on every model.
            //
            // Hamlib runs the echo stage only while `serial_USB_echo_off` is 0
            // (`frame.c:303` at `ba5c3640c`), which it learns from the link: it
            // starts at -1 (`icom.c:681`, echo stage skipped), and is set to 0
            // only when an echo is actually read (`frame.c:455-459`,
            // `icom.c:747-750`). So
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
            // A bare FD is the end of an `... FC FD` collision answer whose FC
            // ended the previous frame; it is not a frame. Hamlib reads it as
            // -RIG_EPROTO (`frame.c:775-778`), which is retried; it is skipped
            // here so a command after a collision that was not flushed (no
            // exchange retry) does not fail on it.
            if !data.isEmpty, data.allSatisfy({ $0 == CIVFrame.terminator }), skipsRemaining > 0 {
                skipsRemaining -= 1
                continue
            }

            if data.contains(0xFC) {
                guard echoPending, linkEchoes == true, let resend = lastSentFrame,
                      collisionRetries < Self.collisionRetryBudget,
                      await !transactionGate.unkeyWaiting else {
                    throw RigError.busy
                }
                collisionRetries += 1
                try await CATTransactionGate.pause(for: collisionRetryDelay)
                // Drop the rest of the jam so it is not read as a second
                // collision; the radio dropped our command, so nothing in the
                // port answers it. `sendFrame` flushes itself on the IC-7100 / IC-705
                // while the idle reader is off.
                if !flushesBeforeEachCommand {
                    try await transport.flush()
                }
                asyncReception.carry.removeAll()
                try await sendFrame(resend)
                continue
            }

            let restored = Self.restoringSinglePreamble(
                data, echoOf: echoPending ? lastSentFrame : nil,
                controller: commandSet.controllerAddress)
            guard let frame = try? CIVFrame.parse(restored) else {
                // A frame not starting `FE` is -RIG_EPROTO from
                // `read_icom_frame` (`frame.c:775-778`), which is retried.
                // In the reply stage Hamlib skips an `FE` frame longer than
                // an ACK whose command is not ours (`frame.c:483-491`).
                // Divergence: in the echo stage Hamlib skips that too
                // (`frame.c:352-358`) and fails without a retry if no reply
                // follows (bus error, `frame.c:318-323`); a garbled echo
                // means our command met a collision on the bus, so it is a
                // protocol error here and the exchange is retried.
                if !inEchoStage, let sent = lastSentFrame,
                   Self.isForeignGarble([UInt8](restored), after: sent), skipsRemaining > 0 {
                    skipsRemaining -= 1
                    continue
                }
                throw RigError.invalidResponse
            }

            // Skip our own command echo (radios like IC-7100
            // echo every command on the bus before their reply).
            if commandSet.echoesCommands && frame.isEcho {
                echoPending = false
                echoSeenForLastSend = true
                noteLinkEchoes(true)
                if skipsRemaining > 0 {
                    skipsRemaining -= 1
                    continue
                } else if clock.now < asyncDeadline {
                    // Unsolicited frames ahead of the echo spent the
                    // budget (a USB scope sweep is 11 frames); the echo
                    // is still never the reply. Same bound as theirs.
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
                } else if inEchoStage {
                    throw IcomExchangeFailure.echoMissing
                } else {
                    // Never the reply: Hamlib skips async frames
                    // (`frame.c:465-469`) and ends the try with -RIG_ETIMEOUT
                    // once they have run past the timeout (`frame.c:613-628`).
                    // Through v1.6.0 this frame was returned and the command
                    // failed (`07 00` "rejected", IC-7100 bench 2026-12-25).
                    throw RigError.timeout
                }
            }

            // A reply is an ACK/NAK, or carries the command we sent. Any other
            // data frame is a late reply to an earlier command or one meant for
            // another controller; skip it and read on (`frame.c:478-491` at
            // `ba5c3640c`, upstream `4a9adfd`). Through v1.4.1 it was returned, so every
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

    /// True when `bytes`, a frame ``CIVFrame/parse(_:)`` rejected, is one
    /// Hamlib's reply stage skips: it starts `FE`, is longer than an ACK
    /// frame, and byte 4 is neither ACK, NAK, collision nor the command
    /// `sent` carried (`frame.c:483-491`, `icom_frame_matches_cmd`).
    static func isForeignGarble(_ bytes: [UInt8], after sent: CIVFrame) -> Bool {
        guard bytes.count > 6, bytes[0] == 0xFE,
              ![CIVFrame.ack, CIVFrame.nak, 0xFC].contains(bytes[4]) else { return false }
        return !bytes[4...].starts(with: sent.command.prefix(2))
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
