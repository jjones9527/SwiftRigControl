import Foundation

// Mode through `0x26 [vfo, mode, data, filter]` (C_SEND_SEL_MODE) on command
// sets with `usesSelectedBandModeCommand` (the IC-9700), addressed with the
// same selected / unselected VFO byte as the `0x25` frequency path
// (`IcomCIVProtocol+SelectedVFOFrequency.swift`).
//
// Why: `0x04` / `0x06` act on the CI-V operating band, like `0x03` / `0x05`.
// On the bench (2026-12-09, LAN; UHF 444.100 selected, Sub VHF 145.030, both
// D-STAR) rigctld `M FM 0` answered RPRT 0 but changed the Sub band to FM,
// and `m` then read `FM` from the Sub band while UHF stayed D-STAR.
//
// Hamlib `8e7062d` for the IC-9700 (`RIG_TARGETABLE_MODE`, `ic9700.c:277`;
// `x25x26_always`, `ic9700.c:205`):
// - Sub, Sub-A and Sub-B select the band and use `0x04` / `0x06`
//   (`icom.c:2440-2447`, `2863-2870`); every other VFO uses `0x26`.
// - Read: `0x26 vfo` -> `26 vfo mode data filter` (`icom_get_mode_x26`,
//   `icom.c:2251-2289`; parsed at `icom.c:2703-2712`). The DATA flag comes
//   from that frame, with no `0x1A 0x06` (`icom.c:2917-2923`).
// - Write: `icom_set_mode` reads the mode first (`icom.c:2481`), sends no
//   `0x06` (`icom.c:2521-2529`), then `icom_set_mode_x26` sends
//   `26 vfo mode data filter` (`icom.c:2291-2416`). The filter is the one
//   just read ("Skip filter selection, because at least IC-7300 has a bug
//   defaulting to filter 2 when changing mode. Tested on IC-7300 and
//   IC-9700", `icom.c:2313-2316`), except FM / PKTFM, whose filter comes
//   from the passband (`icom.c:2362-2378`: normal -> FIL1, > 7 kHz FIL2),
//   and WFM, always FIL1 (`icom.c:2380-2390`).
//
// Divergences:
// - FM, FM-N, DATA-FM, WFM and AM-N take this library's filter for the mode
//   (`modeFilter(for:)`: FIL1, or FIL2 for the narrow modes), the nearest
//   match to Hamlib's passband rule; other modes keep the current filter,
//   as in Hamlib.
// - `.main` / `.sub`, and `.a` / `.b` after an explicit `selectVFO(.sub)`,
//   keep the `0x07` + `0x04` / `0x06` path, as for frequency.
// - A NAKed `0x26` read (satellite mode) falls back to `0x07` + `0x04` for
//   that call; Hamlib returns the error (`icom.c:2709-2719`, no probing with
//   `x25x26_always`). A NAKed `0x26` write, or a NAKed read before it, is
//   reported: Hamlib then sends `0x1A 0x06` (`icom.c:2606-2615`), which
//   would set the DATA flag on whichever band the CI-V pointer is on.

extension IcomCIVProtocol {

    /// The `0x26` VFO byte for `vfo`, or `nil` when the mode must go
    /// through the select-and-`0x04` / `0x06` path.
    func selectedBandModeNumber(for vfo: VFO) -> UInt8? {
        guard commandSet.usesSelectedBandModeCommand else { return nil }
        return selectedVFONumber(for: vfo)
    }

    /// Reads `0x26 number`. Returns `nil` if the radio NAKs it.
    func readSelectedBandMode(number: UInt8) async throws -> (mode: UInt8, data: UInt8, filter: UInt8)? {
        try await sendFrame(CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.targetableMode],
            data: [number]
        ))
        let response = try await receiveFrame()
        if response.isNak { return nil }
        guard response.command == [CIVFrame.Command.targetableMode],
              response.data.count == 4,
              response.data[0] == number else {
            throw RigError.invalidResponse
        }
        return (response.data[1], response.data[2], response.data[3])
    }

    /// Reads the mode of the selected / unselected VFO.
    func getSelectedBandMode(number: UInt8) async throws -> Mode? {
        guard let reply = try await readSelectedBandMode(number: number) else { return nil }
        return try icomCodeToMode(reply.mode, filter: reply.filter, isData: reply.data != 0x00)
    }

    /// Writes `0x26 number mode data filter`, keeping the current filter
    /// except for the modes whose filter is part of the mode.
    func setSelectedBandMode(_ mode: Mode, number: UInt8) async throws {
        let modeCode = try modeToIcomCode(mode)
        guard let current = try await readSelectedBandMode(number: number) else {
            throw RigError.commandFailed("Radio rejected the selected-VFO mode read (0x26)")
        }
        let filter: UInt8
        switch mode {
        case .fm, .fmN, .dataFM, .wfm, .amN: filter = modeFilter(for: mode)
        default: filter = current.filter
        }
        try await sendFrame(CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.targetableMode],
            data: [number, modeCode, isDataMode(mode) ? 0x01 : 0x00, filter]
        ))
        guard try await receiveFrame().isAck else {
            throw RigError.commandFailed("Radio rejected mode \(mode)")
        }
    }
}
