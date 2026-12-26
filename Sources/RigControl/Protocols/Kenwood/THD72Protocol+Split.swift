import Foundation

// MARK: - Split (TH-D72 / TH-D72A)
//
// The TH-D72 has no split state of its own. `BC` reads or sets the control
// band, `BC n` with the bare reply `BC n` (`thd72_get_vfo` accepts length 4
// only, thd72.c:218-258; the bench read `BC 0` / `BC 1` on 2026-12-25), and
// the radio transmits on the control band. Hamlib (ba5c3640c) emulates split
// in the backend:
//
//   set   `thd72_set_split_vfo` (thd72.c:260-302) refuses any TX VFO but B
//         with -RIG_EINVAL (thd72.c:268-271), for split on and off alike;
//         for TX VFO B it puts both bands in VFO mode (`VMC 0,0`, `VMC 1,0`),
//         leaves band B in control (`BC 1`) and records the split argument
//         in `priv->split`. The TH-D72 caps are RIG_TARGETABLE_FREQ
//         (thd72.c:1701), so rig_set_split_vfo (rig.c:6620-6625) sends no
//         set_vfo around it.
//   PTT   `thd72_set_ptt` (thd72.c:193-216) sends `BC 1` before `TX` while
//         `priv->split` is on, else `BC 0`: split means "transmit on band B".
//   get   `thd72_get_split_vfo` (thd72.c:304-339) sends `BC`, requires the
//         4-character reply, then reads the TX band from `buf[5]`, past the
//         end of `BC n`. kenwood_safe_transaction zero-fills the buffer
//         (kenwood.c:1306), so that byte is NUL and the call returns
//         -RIG_EPROTO on every healthy radio; a `BC n,m` reply fails its
//         length check instead.
//
// Split on is Hamlib's `S 1 VFOB` exactly: `VMC 0,0`, `VMC 1,0`, `BC 1`.
//
// Split off diverges. Hamlib has no coherent "off" on this radio:
//   - `S 0 VFOA` (or any TX VFO but B) is -RIG_EINVAL from the backend and
//     `priv->split` stays on, so PTT keeps keying band B. rig.c skips the
//     backend only when its cache already says split off with that TX VFO
//     (rig.c:6628-6635).
//   - `S 0 VFOB` re-sends the split-on sequence: band B is left in control
//     while PTT now keys band A (`BC 0` before `TX`), so the radio receives
//     on B and transmits on A, which is split in all but name.
// We send `BC 0` and clear the flag: band A back in control, the band
// `thd72_set_ptt` keys with split off, so receive and transmit are the same
// band again. That is the radio state Hamlib's `thd72_set_vfo(RIG_VFO_A)`
// (`BC 0`, thd72.c:163-191) gives with `priv->split` clear. The library API
// (`setSplit(_:)`) has no TX VFO argument, so there is nothing to refuse.
//
// `VMC` is doubtful on this radio: Hamlib's own th.c says the TH-D72A has no
// `VMC` (th.c:450-455 in th_set_vfo, th.c:560-567 in th_get_vfo_char), while
// thd72.c sends it for split. It only forces VFO mode, which split does not
// need (PTT selects the band), so a rejected `VMC` (`N`/`?`) is tolerated;
// a rejected `BC` (for example `N` while transmitting) fails the call and
// leaves the split flag unchanged, as Hamlib's set_split_vfo returns before
// setting `priv->split`.
//
// So the state that defines split is the backend's flag, and that is what
// ``getSplit()`` returns, with no radio I/O (off until ``setSplit(_:)``
// turns it on, as Hamlib's priv data starts zeroed). Divergence: Hamlib's
// `get_split_vfo` fails as above, and its `BC` read could not tell split
// from a front-panel band change anyway. Through v1.6.0 this parsed
// `BC n,m` and threw `invalidResponse` on the real radio.

extension THD72Protocol {

    /// Turns split on or off (TH-D72 / TH-D72A only).
    ///
    /// On: both bands to VFO mode and band B to control, as Hamlib's
    /// `thd72_set_split_vfo`; while on, ``setPTT(_:)`` transmits on band B.
    /// Off: band A back in control, the band ``setPTT(_:)`` then keys (see
    /// the file comment for why this differs from Hamlib).
    ///
    /// ```swift
    /// try await thd72.setSplit(true)   // VMC 0,0  VMC 1,0  BC 1
    /// try await thd72.setSplit(false)  // BC 0
    /// ```
    ///
    /// - Parameter enabled: `true` to transmit on band B.
    /// - Throws: ``RigError/unsupportedOperation(_:)`` on radios without
    ///   split, ``RigError/commandFailed(_:)`` if the radio refuses the band
    ///   change, or a transport error.
    public func setSplit(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await setSplitInTransaction(enabled)
        }
    }

    func setSplitInTransaction(_ enabled: Bool) async throws {
        guard capabilities.hasSplit else {
            throw RigError.unsupportedOperation("Split operation not supported")
        }
        if enabled {
            // Replies not checked: see the file comment on `VMC`.
            try await sendCommand("VMC 0,0")
            _ = try await receiveResponse()
            try await sendCommand("VMC 1,0")
            _ = try await receiveResponse()
        }
        let command = enabled ? "BC 1" : "BC 0"
        try await sendCommand(command)
        guard !["?", "N", "E"].contains(try await receiveResponse()) else {
            throw RigError.commandFailed("Radio rejected \(command)")
        }
        splitEnabled = enabled
    }

    /// Whether split is on: the flag ``setSplit(_:)`` set, as Hamlib's
    /// `priv->split`. The radio has no split state to read (see the file
    /// comment), so this sends nothing.
    ///
    /// - Returns: `true` while split is on.
    /// - Throws: ``RigError/unsupportedOperation(_:)`` on radios without split.
    public func getSplit() async throws -> Bool {
        guard capabilities.hasSplit else {
            throw RigError.unsupportedOperation("Split operation not supported")
        }
        return splitEnabled
    }
}
