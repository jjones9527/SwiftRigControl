import Foundation

// MARK: - IC-9700 satellite mode: writing the TX (Sub) band as Hamlib does
//
// With satellite mode on and Hamlib's cached split on, rigctld `I` and `X`
// reach `icom_set_split_freq` / `icom_set_split_mode` (`icom.c:6004-6205`,
// `6388-6490` at `ba5c3640c`). The IC-9700's targetable flags are cleared
// there (`icom_satmode_fix`, `icom.c:1041-1057`), it has no XCHG
// (`no_xchg`, `ic9700.c:163`), so both take the select-and-restore path,
// like the reads in IcomCIVProtocol+SatelliteSplitRead:
//
// 1. `I` only, while Hamlib's current VFO is unknown (``currVFO``):
//    `icom_set_default_vfo` (`icom.c:1261-1290`) selects Main, then A, which
//    is Main in satellite mode: `07 D0`, `03`, `03`, `07 D0`, `03`, `03`.
// 2. `16 5A`: `icom_get_split_vfos_from_snapshot` (`icom.c:5944-5963`);
//    satellite mode on gives RX Main, TX Sub.
// 3. `rig_set_vfo(Sub)`: `07 D1`, `03`, `03` (`rig.c:4198-4206`; the
//    `03` loop, `icom.c:1778-1784`).
// 4. `I`: `05 f`, then `03`, `03`. `X`: the mode set of
//    IcomCIVProtocol+SatelliteModeMode (the reads, `06`, `1A 03`, `1A 06`;
//    no `26`, as the VFO is named Sub, `icom.c:2444-2449`).
// 5. `rig_set_vfo(Main)`: `07 D0`, `03`, `03`.
//
// Measured with rigctl `ba5c3640c` against a stateful CI-V fake (2026-12-28),
// Main 145.902920 USB, Sub 435.091292 LSB:
//
//   `S 1 Sub I 435000000`  16 5A | 07 D0, 03, 03, 07 D0, 03, 03, 16 5A, 07 D1,
//                          03, 03, 05 00 00 00 35 04, 03, 03, 07 D0, 03, 03
//   `V VFOA S 1 Sub I ...` the same `I` without its first six frames
//   `S 1 Sub X USB 0`      16 5A | 16 5A, 07 D1, 03, 03, 04, 1A 03, 1A 06,
//                          06 01, 1A 03 28, 1A 06 00 00, 07 D0, 03, 03
//   `S 1 Sub X CW 500`     ... 06 03 02, 1A 03 09, 1A 06 00 00, 1A 03 09 ...
//
// Errors part-way return without selecting Main again, as Hamlib's
// `RETURNFUNC` does there. Not modelled: a `16 5A` read that fails or reports
// satellite mode off (Hamlib then writes the cached TX VFO with satellite
// mode off; this answers as before, with only the read sent); a second `X`
// within Hamlib's 500 ms mode cache, where Hamlib skips the reads.

extension IcomCIVProtocol {

    /// Writes the Sub band's frequency with Hamlib's frames (rigctld `I` in
    /// satellite mode), then selects Main.
    ///
    /// - Parameters:
    ///   - hz: The frequency in hertz.
    ///   - currentVFOUnknown: Hamlib's current VFO is unknown (`currVFO`), so
    ///     it selects its default first.
    /// - Returns: `false` when the `16 5A` read failed or reported satellite
    ///   mode off; nothing was written then.
    /// - Throws: A command error from the selects, reads or write.
    func writeSatelliteTransmitFrequency(_ hz: UInt64, currentVFOUnknown: Bool) async throws -> Bool {
        try await withCATTransaction {
            if currentVFOUnknown {
                for _ in 0..<2 {
                    try await selectBandInTransaction(.main)
                    _ = try await readFrequencyAfterHamlibSelect()
                }
            }
            guard (try? await getFunctionInTransaction(.satelliteMode)) == true else { return false }
            try await selectBandInTransaction(.sub)
            _ = try await readFrequencyAfterHamlibSelect()
            try await writeFrequencyOnSelectedVFO(hz)
            _ = try await readFrequencyAfterHamlibSelect()
            try await selectBandInTransaction(.main)
            _ = try await readFrequencyAfterHamlibSelect()
            return true
        }
    }

    /// Sets the Sub band's mode with Hamlib's frames (rigctld `X` in
    /// satellite mode), then selects Main.
    ///
    /// - Parameters:
    ///   - mode: The mode.
    ///   - passband: Hamlib's passband: ``normalPassband`` (0), a width in
    ///     hertz, a filter number 1-3, or ``unchangedPassband``.
    /// - Returns: `false` when the `16 5A` read failed or reported satellite
    ///   mode off; nothing was written then.
    /// - Throws: A command error from the selects, reads or writes.
    func writeSatelliteTransmitMode(_ mode: Mode, passband: Int) async throws -> Bool {
        try await withCATTransaction {
            guard (try? await getFunctionInTransaction(.satelliteMode)) == true else { return false }
            try await selectBandInTransaction(.sub)
            _ = try await readFrequencyAfterHamlibSelect()
            try await setModeWithHamlibPassband(mode, passband: passband, dataFlagFrame: true)
            try await selectBandInTransaction(.main)
            _ = try await readFrequencyAfterHamlibSelect()
            return true
        }
    }
}
