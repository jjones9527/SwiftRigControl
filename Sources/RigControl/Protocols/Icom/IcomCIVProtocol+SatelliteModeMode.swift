import Foundation

// MARK: - IC-9700 mode set in satellite mode
//
// Hamlib clears the IC-9700's targetable flags in satellite mode
// (`icom_satmode_fix`, `icom.c:1041-1057` at `ba5c3640c`), so its mode set
// there selects the band and runs `icom_set_mode` (`icom.c:2422-2665`) on it:
//
// 1. `07 D0` / `07 D1` (`set_vfo_curr`, `icom.c:2451-2459`), when the band
//    is not already the current one.
// 2. `04`, `1A 03`, `1A 06`: the mode read before the set (`icom.c:2482-2483`),
//    IcomCIVProtocol+HamlibModeRead. No `1A 03` when the band is in FM
//    (`icom.c:2806-2811`, IC-9700 only among these).
// 3. `06 mode [filter]`, then `1A 03 nn` (`icom_set_mode_without_data`,
//    `icom.c:2166-2249`), with the passband rule of
//    IcomCIVProtocol+HamlibPassband and the IC-9700 filter list
//    (`ic9700.c:397-412`: SSB 2400, CW / RTTY 500, AM 6000, FM 15000).
// 4. `1A 06 data filter` (`icom.c:2614-2617`), and the second `1A 03` when
//    the passband is above 3 Hz and differs from the width read
//    (`icom.c:2649-2654`).
//
// Measured with rigctl `ba5c3640c` against a stateful CI-V fake that NAKs
// `25` / `26` in satellite mode, as the radio does (bench 2026-12-27), with
// Sub on LSB:
//
//   `--vfo M VFOB USB 0`  07 D1, 03, 03, 04, 1A 03, 1A 06, 06 01, 1A 03 28,
//                         26 00, 26 00 01 00 00, 1A 06 00 00
//   `X USB 0` (split on)  16 5A, 07 D1, 03, 03, 04, 1A 03, 1A 06, 06 01,
//                         1A 03 28, 1A 06 00 00, 07 D0, 03, 03
//   `M CW 500` on Sub     04, 1A 03, 1A 06, 06 03 02, 1A 03 09, 26 00,
//                         26 00 03 00 05, 1A 06 00 00, 1A 03 09
//
// This library sends steps 1-4 for the mode sets that address the Sub band
// or that were refused before 2026-12-28 (owner decision 2026-12-28:
// satellite mode only): `.b`, `.sub`, and `.a` while ``currentVFO`` is `.b`
// (Main, as Hamlib's A in satellite mode). Library calls:
//
//   `setMode(.usb, vfo: .b)`  07 D1, 04, 1A 03, 1A 06, 06 01, 1A 03 28,
//                             1A 06 00 00, 07 D0
//
// Divergences:
// - No `26 00` read and `26 00 mode data filter` write before the `1A 06`.
//   Hamlib tries them when the VFO is not named Sub (`force_vfo_swap`,
//   `icom.c:2444-2449`, `2598-2610`) although its own comment says the radio
//   cannot execute `0x26` in satellite mode (`icom.c:1040`); a real IC-9700
//   NAKs `26` there (bench 2026-12-27), so Hamlib then sends the `1A 06`
//   this library sends. On the bench `25 00` read Main with Sub selected
//   (2026-12-25), so a `26 00` the radio did accept could set Main's mode.
// - The band selected before is selected again afterwards (the usual
//   restore, IcomCIVProtocol+VFORestore). Hamlib's `icom_set_mode` returns
//   before its restore for a passband of 3 Hz or less (`icom.c:2643-2647`),
//   which leaves Sub selected after `M VFOB USB 0`: the bench bug the restore
//   exists for. Through the rigctld bridge a request with no VFO token on the
//   current band sends no select and no restore, as Hamlib.
// - No `03` reads after the select (Hamlib's `rig_set_vfo` reads the
//   frequency, `rig.c:4198-4206`); the rigctld `X` path sends them
//   (IcomCIVProtocol+SatelliteSplitWrite).
// - The DATA flag's filter byte, as on the IC-9100
//   (IcomCIVProtocol+HamlibModeRead): the filter the radio reported, where
//   Hamlib sends the `04` reply's mode byte.
//
// Unchanged in satellite mode (hardware-verified bytes, owner rule): `.a`
// while ``currentVFO`` is `.a` or `.main` (`26 00`), `.main`, and `.a` while
// ``currentVFO`` is `.sub` (the band select and `06` path). Outside
// satellite mode nothing here applies. Not bench-run: see ROADMAP.
//
// Until 2026-12-28 `.b`, and `.a` while ``currentVFO`` was `.b`, were refused
// with no bytes (`RigError.unsupportedOperation`, rigctld `RPRT -11`), and
// `.sub` sent `07 D1`, `06 mode FIL1`, `1A 06`, `07 D0`.

extension IcomCIVProtocol {

    /// Whether a mode set on `vfo` follows Hamlib's satellite-mode sequence
    /// (see above): the IC-9700 in satellite mode, for `.b`, `.sub`, and
    /// `.a` while ``currentVFO`` is `.b`.
    func setsModeAsHamlibInSatelliteMode(vfo: VFO) -> Bool {
        guard routesVFOsToBands, commandSet.usesSelectedBandModeCommand else { return false }
        switch vfo {
        case .b, .sub: return true
        case .a: return currentVFO == .b
        case .main: return false
        }
    }

    /// Sets `mode` on `vfo`'s band with Hamlib's satellite-mode sequence:
    /// select, the reads, `06`, `1A 03`, `1A 06`, then the usual restore.
    ///
    /// - Parameters:
    ///   - passband: Hamlib's passband; ``normalPassband`` when `nil`.
    ///   - selectingVFO: `false` for the memory-channel path (no select).
    func setModeAsHamlibInSatelliteMode(
        _ mode: Mode, vfo: VFO, passband: Int?, selectingVFO: Bool
    ) async throws {
        try await withVFOSelected(vfo, selecting: selectingVFO) {
            try await setModeWithHamlibPassband(
                mode, passband: passband ?? Self.normalPassband, dataFlagFrame: true)
        }
    }
}
