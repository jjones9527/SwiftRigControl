import Foundation

// Frequency through `0x25` (C_SEND_SEL_FREQ, selected / unselected VFO) on
// command sets with `usesSelectedVFOFrequencyCommand` (the IC-9700).
//
// Why: `0x03` / `0x05` act on the CI-V operating band, which `0x07 0xD0` /
// `0xD1` move and which need not be the band the operator has selected. On
// the bench (2026-12-09, USB and LAN) the IC-9700 answered `0x03` with the
// Sub band (145.030 MHz) while UHF (444.100 MHz) was selected, so
// `frequency(vfo: .a)` and rigctld `f` reported the wrong band and
// `setFrequency(_, vfo: .a)` retuned it. `0x25 0x00` answered 444.100 MHz,
// which is what Hamlib (`rigctl -m 3081 f`) reports.
//
// Hamlib `8e7062d`: `icom_get_freq` sends `0x25` for every IC-9700 VFO but
// Sub (`icom.c:1734-1752`); Sub, Sub-A and Sub-B force the select-and-`0x03`
// path because `0x25` cannot address the Sub band on Main/Sub + A/B radios
// (`icom.c:1725-1732`). `icom_set_freq` is the same with `0x25 vfo freq`
// (`icom.c:1490-1497`, `1530-1535`). The VFO byte is `0x00` for the current
// VFO and `0x01` for the other one (`icom_get_vfo_number_x25x26`,
// `icom.c:10484-10512`).
//
// Divergences:
// - `.main` and `.sub` keep the `0x07 0xD0` / `0xD1` + `0x03` / `0x05`
//   path: they name a band in this library's 4-state model, which the
//   bench readings matched (`\get_vfo_info Main` 444.1, `Sub` 145.03).
// - After an explicit `selectVFO(.sub)`, `.a` / `.b` mean the Sub band's
//   VFOs (4-state model) and keep the old path; Hamlib would read the Main
//   band's unselected VFO there.
// - A NAKed `0x25` read falls back to the old path for that call (the radio
//   NAKs `0x25` in satellite mode, `icom.c:7485`). Hamlib returns the error
//   for the IC-9700 (`x25x26_always`, so no `probing_x25` fallback,
//   `icom.c:1755-1759`). A NAKed write is reported, as Hamlib does: falling
//   back to `0x05` could retune whichever band the CI-V pointer is on.
// - Hamlib flips the VFO byte while transmitting split
//   (`icom.c:10514-10515`); the protocol does not track PTT, so it does not.

extension IcomCIVProtocol {

    /// The `0x25` VFO byte for `vfo`, or `nil` when the frequency must go
    /// through the select-and-`0x03` / `0x05` path: always in satellite mode,
    /// where Hamlib clears the IC-9700's targetable flags
    /// (`icom_satmode_fix`, `icom.c:1041-1057`; IcomCIVProtocol+SatelliteMode).
    func selectedVFOFrequencyNumber(for vfo: VFO) -> UInt8? {
        guard commandSet.usesSelectedVFOFrequencyCommand, !routesVFOsToBands else { return nil }
        return selectedVFONumber(for: vfo)
    }

    /// The `0x25` / `0x26` VFO byte for `vfo` relative to ``currentVFO``
    /// (`icom_get_vfo_number_x25x26`, `icom.c:10484-10512`), or `nil` for
    /// `.main`, `.sub`, and anything after an explicit `selectVFO(.sub)`.
    func selectedVFONumber(for vfo: VFO) -> UInt8? {
        guard currentVFO != .sub else { return nil }
        switch vfo {
        case .a: return currentVFO == .b ? 0x01 : 0x00
        case .b: return currentVFO == .b ? 0x00 : 0x01
        case .main, .sub: return nil
        }
    }

    /// Reads `0x25 number`. Returns `nil` if the radio NAKs it.
    func readSelectedVFOFrequency(number: UInt8) async throws -> UInt64? {
        try await sendFrame(CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.targetableFrequency],
            data: [number]
        ))
        let response = try await receiveFrame()
        if response.isNak { return nil }
        // Reply: 25 vfo f0 f1 f2 f3 f4 (one byte longer than 0x03,
        // icom.c:1750-1751).
        guard response.command == [CIVFrame.Command.targetableFrequency],
              response.data.count == 6,
              response.data[0] == number else {
            throw RigError.invalidResponse
        }
        return try BCDEncoding.decodeFrequency(Array(response.data.dropFirst()))
    }

    /// Writes `0x25 number freq`.
    func writeSelectedVFOFrequency(_ hz: UInt64, number: UInt8) async throws {
        try await sendFrame(CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.targetableFrequency],
            data: [number] + BCDEncoding.encodeFrequency(hz)
        ))
        guard try await receiveFrame().isAck else {
            throw RigError.commandFailed("Radio rejected frequency \(hz) Hz")
        }
    }
}
