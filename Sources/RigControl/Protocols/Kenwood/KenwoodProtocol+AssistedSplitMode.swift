import Foundation

// MARK: - rigctld `X` on FR/FT Kenwoods: Hamlib's assisted split mode
//
// Hamlib `ba5c3640c` has no `set_split_mode` for the TS-590S / TS-590SG
// (nor TS-2000, TS-850S, TS-870S) and their mode is not targetable
// (`ts590.c:1760`), so `rig_set_split_mode` takes its "assisted" path
// (`rig.c:5949-6023`): split off, select the TX VFO, write the mode on the
// current VFO, select the RX VFO back, split on again. "Some rigs exhibit
// undesirable flashing when swapping vfos in split so we turn it off"; on
// these radios `FR` also moves the TX VFO, so selecting VFO A back without
// the final split on would leave split off. Measured with rigctl against
// simts590 (TS-590SG, 2026-12-27), `X USB 0` after split on:
//
//   FR0;FT0;  FR1;  SF1000000000000002;  SH00;  FR0;  FR0;FT1;
//
// (each followed by `ID;`). The mode write is `ts590_set_mode` (`SF` with the
// cached VFO B frequency, 0 when nothing is cached, then `SH`); we write it as
// `M` does (`MD` / `DA`), the same difference as the `M` rows. Until
// 2026-12-27 the bridge read `IF;`, sent `FR1;`, the mode and `FR0;`,
// leaving split off.

extension KenwoodProtocol {

    /// Whether rigctld `X` uses Hamlib's assisted path on this radio
    /// (``setSplitModeAssisted(_:)``).
    nonisolated var usesAssistedSplitMode: Bool { splitProfile == .frFT }

    /// `X` as Hamlib's assisted `rig_set_split_mode`: split off, `FR1`, the
    /// mode, `FR0`, split on (VFO B as TX).
    func setSplitModeAssisted(_ mode: Mode) async throws {
        try await withCATTransaction {
            try await setSplitInTransaction(false)
            try await selectReceiveVFO(.b)
            var failure: Error?
            do {
                try await setModeInTransaction(mode, vfo: .b)
            } catch {
                failure = error
            }
            // Hamlib reverts the VFO and turns split on even after an error.
            try await selectReceiveVFO(.a)
            try await setSplitInTransaction(true)
            if let failure { throw failure }
        }
    }
}
