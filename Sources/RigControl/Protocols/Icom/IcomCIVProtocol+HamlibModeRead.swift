import Foundation

// MARK: - The mode read before a mode set (IC-9100)
//
// On radios with DATA modes Hamlib's `icom_set_mode` reads the mode before
// it writes one ("Do nothing if current mode and width is not changing",
// `icom.c:2475-2485` at `ba5c3640c`). On the IC-9100, whose mode is not
// targetable (`ic9100.c:163`), that read is `icom_get_mode`
// (`icom.c:2850-2990`):
//
// 1. `04`: the mode and the filter byte (`icom_get_mode_without_data`,
//    `icom.c:2688-2760`).
// 2. `1A 03`: the DSP filter width of the selected VFO (`icom_get_dsp_flt`,
//    `icom.c:1950-2051`, called at `icom.c:2811`), sent whatever the mode;
//    the index is a width only for SSB / CW / RTTY (`filtericom`,
//    `icom.c:1948`) and AM (`(i + 1) * 200`). FM reads as 12000
//    (`icom.c:2827-2837`). A refusal is remembered (`no_1a_03_cmd`) and the
//    width reads as 0.
// 3. `1A 06`, only when the mode read is USB, LSB, AM or FM
//    (`icom.c:2899-2925`). A refusal fails the mode set (`icom.c:2486-2490`).
//
// The set then uses what it read: the second `1A 03` goes out only when the
// passband is above 3 Hz and differs from the width read (`icom.c:2617-2627`);
// a DATA mode's `1A 06` filter byte is the filter read (`icom.c:2541-2543`);
// and a keep-the-filter set (`RIG_PASSBAND_NOCHANGE`) of the mode the radio
// is already in sends nothing (`rig_set_mode`, `rig.c:3583-3607`).
//
// Measured with rigctl against a CI-V fake answering `04` with `01 01`,
// `1A 03` with `28` and `1A 06` with `00 02` (2026-12-26):
//
//   `M USB 2400`  04, 1A 03, 1A 06, 06 01 02, 1A 03 28, 1A 06 00 00
//   `M USB 3000`  04, 1A 03, 1A 06, 06 01 01, 1A 03 34, 1A 06 00 00, 1A 03 34
//   `M FM 0`      04, 1A 03, 1A 06, 06 05, 1A 06 00 00
//
// Divergences:
// - Hamlib's filter is the `04` reply's *mode* byte: `modebuf` keeps the
//   command byte, so a two-byte reply leaves `mode_len` at 2 and
//   `priv_data->filter = modebuf[1]` (`icom.c:2732-2745`). Measured: from
//   FM (`04` -> `05 02`), `M PKTLSB 0` sends `1A 06 01 05`. We send the
//   filter byte the radio reported (`02` there), which is what the code
//   means to keep; FIL1 when it is not 1-3. The same goes for the `06`
//   filter byte of a keep-the-filter set (`icom.c:2205-2208`).
// - `rig_set_mode` reads the mode once more before `icom_set_mode` for
//   PKTUSB / PKTLSB and keep-the-filter sets (`rig.c:3583-3591`), so Hamlib
//   sends the three reads twice there; we read once.
//
// Only the IC-9100 reads, and the IC-9700 in satellite mode on B / Sub
// (IcomCIVProtocol+SatelliteModeMode; no `1A 03` read in FM there,
// `icom.c:2806-2811`): the IC-910H has no DATA modes, so Hamlib calls
// `icom_set_mode_without_data` with no read (`icom.c:2459-2473`), and every
// other Icom keeps its own mode set (owner decision for the
// hardware-verified IC-7100, IC-7600, IC-9700 and ID-51).

extension IcomCIVProtocol {

    /// What Hamlib's `icom_get_mode` reported before a mode set.
    struct HamlibModeReading: Equatable, Sendable {
        /// The mode, DATA flag included.
        let mode: Mode
        /// The `04` filter byte (1 when the reply has none, `icom.c:2742`).
        let filter: UInt8
        /// The width in hertz, 0 when none was read.
        let width: Int
    }

    /// Reads `04`, `1A 03` and (for USB, LSB, AM, FM) `1A 06` on the
    /// selected VFO, as Hamlib does before a mode set (see above).
    ///
    /// - Throws: `RigError.commandFailed` when `04` or `1A 06` is refused
    ///   or malformed: Hamlib fails the mode set then with -RIG_ERJCTED
    ///   (`RPRT -9`) for a NAK and a wrong-length reply alike
    ///   (`icom.c:2756-2760`, `2933-2958`). Until 2026-12-27 `RPRT -8`.
    func readModeBeforeHamlibSet() async throws -> HamlibModeReading {
        try await sendFrame(CIVFrame(to: civAddress, command: commandSet.readModeCommand()))
        let response = try await receiveFrame()
        guard let code = try? commandSet.parseModeResponse(response) else {
            throw RigError.commandFailed("Mode read refused before the mode set")
        }
        let filter = response.data.count >= 2 ? response.data[1] : CIVFrame.FilterCode.fil1
        let base = try icomCodeToMode(code, filter: filter)

        // The IC-9700 reads no width in FM (`icom.c:2806-2811`) and takes it
        // from the filter (`icom.c:2826-2836`).
        let fmOnIC9700 = radioModel == .ic9700 && base == .fm
        let index = fmOnIC9700 ? nil : try await readDSPFilterWidthIndexIgnoringRefusal()
        var width = 0
        switch base {
        case .fm:
            width = fmOnIC9700
                ? RigctldCommandHandler.satelliteFMWidth(base, filter: filter) ?? 12_000 : 12_000
        case .am:
            if let index, index <= 49 { width = (index + 1) * 200 }
        case .usb, .lsb, .cw, .cwR, .rtty, .rttyR:
            if let index { width = Self.dspFilterWidths[min(index, Self.dspFilterWidths.count - 1)] }
        default:
            break
        }

        let dataCapable: Set<UInt8> = [
            CIVFrame.ModeCode.usb, CIVFrame.ModeCode.lsb, CIVFrame.ModeCode.am, CIVFrame.ModeCode.fm,
        ]
        guard dataCapable.contains(code) else {
            return HamlibModeReading(mode: base, filter: filter, width: width)
        }
        let flag: (dataMode: UInt8, filter: UInt8)
        do {
            flag = try await readDataModeFlag()
        } catch RigError.invalidResponse {
            throw RigError.commandFailed("DATA mode read refused before the mode set")
        }
        let mode = try icomCodeToMode(code, filter: filter, isData: flag.dataMode != 0x00)
        return HamlibModeReading(mode: mode, filter: filter, width: width)
    }

    /// `1A 03` read: the BCD index, or `nil` when refused (remembered, as
    /// `no_1a_03_cmd`) or unreadable. Not sent once refused.
    private func readDSPFilterWidthIndexIgnoringRefusal() async throws -> Int? {
        guard !dspFilterWidthCommandRejected else { return nil }
        try await sendFrame(CIVFrame(
            to: civAddress, command: [CIVFrame.Command.advancedSettings, CIVFrame.AdvancedCode.filterWidth]))
        let response = try await receiveFrame()
        if response.isNak {
            dspFilterWidthCommandRejected = true
            return nil
        }
        guard response.command == [CIVFrame.Command.advancedSettings], response.data.count == 2,
              response.data[0] == CIVFrame.AdvancedCode.filterWidth else { return nil }
        return Self.decodeBCDByte(response.data[1])
    }
}
