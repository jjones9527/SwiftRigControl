import Foundation

// MARK: - Split (TH-D72 / TH-D72A)
//
// The TH-D72 has no split state of its own. `BC` reads or sets the control
// band, `BC n` with the bare reply `BC n` (`thd72_get_vfo` accepts length 4
// only, thd72.c:218-258; the bench read `BC 0` / `BC 1` on 2026-12-25), and
// the radio transmits on the control band. Hamlib (ba5c3640c) emulates split
// in the backend:
//
//   set   `thd72_set_split_vfo` (thd72.c:260-302) puts both bands in VFO mode
//         (`VMC 0,0`, `VMC 1,0`), leaves band B in control (`BC 1`) and
//         records the flag in `priv->split`.
//   PTT   `thd72_set_ptt` (thd72.c:193-216) sends `BC 1` before `TX` while
//         `priv->split` is on, else `BC 0`: split means "transmit on band B".
//   get   `thd72_get_split_vfo` (thd72.c:304-339) sends `BC`, requires the
//         4-character reply, then reads the TX band from `buf[5]`, past the
//         end of `BC n`. kenwood_safe_transaction zero-fills the buffer
//         (kenwood.c:1306), so that byte is NUL and the call returns
//         -RIG_EPROTO on every healthy radio; a `BC n,m` reply fails its
//         length check instead.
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
    /// Off: band A back in control.
    ///
    /// - Parameter enabled: `true` to transmit on band B.
    /// - Throws: ``RigError/unsupportedOperation(_:)`` on radios without
    ///   split, or a transport error.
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
            try await sendCommand("VMC 0,0")
            _ = try await receiveResponse()
            try await sendCommand("VMC 1,0")
            _ = try await receiveResponse()
            try await sendCommand("BC 1")
            _ = try await receiveResponse()
        } else {
            try await sendCommand("BC 0")
            _ = try await receiveResponse()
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
