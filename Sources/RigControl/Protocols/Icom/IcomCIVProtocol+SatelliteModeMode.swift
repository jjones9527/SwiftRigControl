import Foundation

// MARK: - IC-9700 mode set in satellite mode
//
// Hamlib clears the IC-9700's targetable flags in satellite mode
// (`icom_satmode_fix`, `icom.c:1041-1057` at `ba5c3640c`), so its mode set
// there is the band select, the `04` / `1A 03` / `1A 06` reads, `06 mm` and
// `1A 06 dd ff` on the selected band, then the restore (`icom_set_mode`,
// `icom.c:2423-2660`), where this library sends `26 vfo mode data filter`.
//
// The IC-9700's mode-set bytes are hardware-verified and are kept by owner
// decision, so satellite mode does not move them to Hamlib's sequence. What
// changes is that `.b` now selects the Sub band there (`07 D1`,
// IcomCIVProtocol+SatelliteMode), so a `26 00` / `26 01` written relative to
// it would land on a band nobody asked for (bench 2026-12-25: `25 00` reads
// Main even with Sub selected). So in satellite mode:
//
// - `.a` while ``currentVFO`` is `.a` or `.main`: `26 00` as always.
// - `.main` / `.sub`, and `.a` while ``currentVFO`` is `.sub`: the band
//   select and `06` path these always took.
// - `.b`, and `.a` while ``currentVFO`` is `.b`: refused with no bytes
//   (`RigError.unsupportedOperation`, rigctld `RPRT -11`), pending a bench run
//   and an owner decision on Hamlib's sequence. Before 2026-12-26 these sent
//   `26 01` / `26 00`, which Hamlib says the radio cannot execute there.

extension IcomCIVProtocol {

    /// Throws for the IC-9700 satellite-mode mode sets that are refused (see
    /// above); returns `false` otherwise, so the caller sets the mode as before.
    func refusesSatelliteModeSet(vfo: VFO) async throws -> Bool {
        guard routesVFOsToBands, commandSet.usesSelectedBandModeCommand else { return false }
        let refused = vfo == .b || (vfo == .a && currentVFO == .b)
        if refused {
            throw RigError.unsupportedOperation(
                "IC-9700 satellite mode: mode on VFO B / the Sub band through VFO B is not set (pending a bench run)")
        }
        return false
    }
}
