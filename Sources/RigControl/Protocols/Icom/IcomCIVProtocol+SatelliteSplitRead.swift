import Foundation

// MARK: - IC-9700 satellite mode: reading the TX (Sub) band as Hamlib does
//
// With satellite mode on, Hamlib clears the IC-9700's targetable flags
// (`icom_satmode_fix`, `icom.c:1041-1057` at `ba5c3640c`), so
// `icom_get_split_freq` skips its `25` / `1C 03` block (`icom.c:6259-6300`)
// and `icom_get_split_mode` its `26` read (`icom.c:6513-6517`). The IC-9700
// has no XCHG there (`no_xchg`, `ic9700.c:163`) and is not A / B only, so
// both fall to the select-and-restore path (`icom.c:6340-6366`, `6561-6583`):
//
// 1. `icom_get_split_vfos_from_snapshot` reads `16 5A` (`icom.c:5944-5963`);
//    satellite mode on gives RX Main, TX Sub.
// 2. `rig_set_vfo(Sub)`: `07 D1`, then `rig_set_vfo` reads the frequency
//    (`rig.c:4198-4206`) with `icom_get_freq`, which sends `03` twice: its
//    loop only stops early when `freqbuf[4]` is `0x03` (`icom.c:1778-1784`),
//    which no 2 m / 70 cm / 23 cm frequency gives.
// 3. The frequency from Hamlib's cache (no I/O), or the mode: `04`, then
//    `1A 06` for USB / LSB / FM / AM (`icom.c:2911-2930`).
// 4. `rig_set_vfo(Main)`: `07 D0`, `03`, `03`.
//
// Measured with rigctl `ba5c3640c` against a stateful CI-V fake
// (2026-12-27), and matching the 2026-12-27 bench of rigctl 4.7.2 on a real
// IC-9700 (Main 145.902920 USB, Sub 435.091292 LSB): `S 1 Sub` then `i`
// sends `16 5A`, `07 D1`, `03`, `03`, `07 D0`, `03`, `03` and prints
// 435091292; `x` sends `16 5A`, `07 D1`, `03`, `03`, `04`, `1A 06`, `07 D0`,
// `03`, `03` and prints LSB.
//
// Not modelled: a `16 5A` read that fails or reports satellite mode off
// (Hamlib then selects the cached TX VFO with satellite mode off); errors
// part-way, where Hamlib returns without selecting Main again.

/// The IC-9700's Sub band as Hamlib's satellite-mode split read sees it.
struct SatelliteTransmitReading: Sendable, Equatable {
    /// The Sub band's frequency in hertz.
    let hz: UInt64
    /// The Sub band's mode, when it was read.
    let mode: Mode?
    /// The `04` filter byte (FIL1-3), when the mode was read.
    let filter: UInt8?
}

extension IcomCIVProtocol {

    /// Reads the Sub band with Hamlib's frames, then selects Main.
    ///
    /// - Parameter includingMode: Read the mode (`x`) as well as the
    ///   frequency (`i`).
    /// - Returns: The reading, or `nil` when the `16 5A` read failed or
    ///   reported satellite mode off (only that frame is sent then).
    /// - Throws: A command error from the selects or reads.
    func readSatelliteTransmitBand(includingMode: Bool) async throws -> SatelliteTransmitReading? {
        try await withCATTransaction {
            guard (try? await getFunctionInTransaction(.satelliteMode)) == true else { return nil }
            try await selectBandInTransaction(.sub)
            let hz = try await readFrequencyAfterHamlibSelect()
            var mode: Mode?
            var filter: UInt8?
            if includingMode {
                (mode, filter) = try await readModeAndFilterOnSelectedBand()
            }
            try await selectBandInTransaction(.main)
            _ = try await readFrequencyAfterHamlibSelect()
            return SatelliteTransmitReading(hz: hz, mode: mode, filter: filter)
        }
    }

    /// `rig_set_vfo`'s frequency read after a select: `03` twice, keeping
    /// the second answer (`icom.c:1778-1784`).
    private func readFrequencyAfterHamlibSelect() async throws -> UInt64 {
        var hz: UInt64 = 0
        for _ in 0..<2 {
            try await sendFrame(CIVFrame(to: civAddress, command: commandSet.readFrequencyCommand()))
            hz = try commandSet.parseFrequencyResponse(try await receiveFrame())
        }
        return hz
    }

    /// `04`, then `1A 06` for the modes with a DATA variant
    /// (`icom.c:2911-2930`), on the selected band.
    private func readModeAndFilterOnSelectedBand() async throws -> (Mode, UInt8) {
        try await sendFrame(CIVFrame(to: civAddress, command: commandSet.readModeCommand()))
        let response = try await receiveFrame()
        let code = try commandSet.parseModeResponse(response)
        let filter = response.data.count >= 2 ? response.data[1] : CIVFrame.FilterCode.fil1
        let dataCapable: Set<UInt8> = [
            CIVFrame.ModeCode.usb, CIVFrame.ModeCode.lsb, CIVFrame.ModeCode.fm, CIVFrame.ModeCode.am,
        ]
        guard dataCapable.contains(code) else { return (try icomCodeToMode(code, filter: filter), filter) }
        let flag = try await readDataModeFlag()
        return (try icomCodeToMode(code, filter: filter, isData: flag.dataMode != 0x00), filter)
    }
}
