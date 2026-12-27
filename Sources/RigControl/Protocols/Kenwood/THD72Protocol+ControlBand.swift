import Foundation

// MARK: - Control band (BC) at connect and on `get_vfo`
//
// The TH-D72 / D74 / D75 have two bands, A and B; `BC` reads the control band
// (`BC n`) and `BC n` sets it. Every per-band command (`FO`, `MD`, `BY`, `MR`)
// names its band, so "the current VFO" is only this actor's ``selectedBand``,
// which Hamlib keeps as its current-VFO state (`thd72_vfoc`, thd72.c:342;
// `thd74_vfoc`, thd74.c:283; Hamlib ba5c3640c). Hamlib establishes it at open:
//
//   TH-D72/D72A  `thd72_open` (thd72.c:149-160) calls rig_set_vfo(RIG_VFO_A):
//                it sends `BC 0`, so band A becomes the control band.
//   TH-D74/D75   `kenwood_open` (thd74.c:2816, 2998; its `ID` probe is in
//                KenwoodHandheldIdentity.swift), then rig_open's initial
//                rig_get_vfo (rig.c:2182) reads `BC` (`thd74_get_vfo`,
//                thd74.c:240-281) and adopts the radio's band.
//
// `get_vfo` reads `BC` on both (`thd72_get_vfo`, thd72.c:218-258) and expects
// exactly `BC 0` or `BC 1`; anything else is RIG_EPROTO.
//
// ``RigController/connect()`` runs ``establishVFOAtConnect()`` after the actor's
// own `connect()` (which only opens the port) and records the band as the
// selected VFO, so the bridge addresses untargeted requests to it.
//
// Divergence: a connect whose `BC` exchange fails still succeeds, with band A
// assumed (the pre-v1.7.0 behaviour), where Hamlib's open fails. Connect did no
// radio I/O before, and a radio that does not answer here (TNC on, PC port off)
// fails on its first real command anyway.

extension THD72Protocol: ReadsSelectedVFO, ReadsVFOAtConnect {

    /// Reads the control band with `BC` and makes it the current band.
    ///
    /// - Returns: `.a` for band A, `.b` for band B.
    /// - Throws: ``RigError/invalidResponse`` for a reply other than `BC 0` /
    ///   `BC 1`, or a transport error.
    func selectedVFO() async throws -> VFO {
        try await withCATTransaction { try await readControlBandInTransaction() }
    }

    /// `thd72_get_vfo` / `thd74_get_vfo`: `BC` answers `BC 0` or `BC 1`.
    func readControlBandInTransaction() async throws -> VFO {
        try await sendCommand("BC")
        let band = try Self.controlBand(from: try await receiveResponse())
        selectedBand = band
        return band
    }

    /// The band in a `BC n` reply (length 4, as Hamlib checks), else nil.
    static func controlBand(from reply: String) throws -> VFO {
        switch reply {
        case "BC 0": return .a
        case "BC 1": return .b
        default: throw RigError.invalidResponse
        }
    }

    /// Establishes the current band once the port is open, as Hamlib's open
    /// does (see the file comment). ``RigController/connect()`` calls it.
    ///
    /// - Returns: The current band, or nil (band A assumed) when the radio
    ///   does not answer.
    func establishVFOAtConnect() async -> VFO? {
        // A new session starts with split off: `BC 0` below undoes the band-B
        // control a previous `setSplit(true)` left. Hamlib keeps `priv->split`
        // across a close and reopen of the same handle; ours starts clean.
        splitEnabled = false
        do {
            return try await withCATTransaction {
                switch family {
                case .thd72:
                    try await sendCommand("BC 0")
                    _ = try Self.controlBand(from: try await receiveResponse())
                    selectedBand = .a
                    return .a
                case .thd74:
                    // kenwood_open's `ID` first; the TH-D72 sends none
                    // (KenwoodHandheldIdentity.swift).
                    identityAtConnect = await KenwoodIdentityProbe.probe(
                        send: { try await sendCommand($0) }, receive: { try await receiveResponse() })
                    if identityAtConnect == .noAnswer { throw RigError.timeout }
                    // On this model's reply, kenwood_open's `AI` read and
                    // `AI 0`; thd74.c has no `.rig_close`, so nothing is
                    // restored (KenwoodAutoInformation.swift).
                    if identityAtConnect == .identified(isTHD75 ? "TH-D75" : "TH-D74") {
                        _ = await KenwoodAutoInformation.openHandheld(
                            .spaced, restores: false,
                            send: { try await sendCommand($0) }, receive: { try await receiveResponse() })
                    }
                    return try await readControlBandInTransaction()
                }
            }
        } catch {
            selectedBand = .a
            return nil
        }
    }
}
