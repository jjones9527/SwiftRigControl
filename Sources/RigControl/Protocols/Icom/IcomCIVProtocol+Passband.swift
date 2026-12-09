import Foundation

// MARK: - Passband (DSP filter width) readback
//
// The `0x04` / `0x26` filter byte only names a preset (FIL1-3); on DSP
// radios each preset is programmable, so the byte says nothing about the
// width. Hamlib reads the width of the selected filter with `0x1A 0x03`
// (`0x1A 0x02` on the IC-7200) and maps the BCD index through
// `filtericom[]` for SSB / CW / RTTY / PKT, or `(index + 1) * 200` for AM
// (`icom_get_dsp_flt`, `icom.c:1946-2051`, upstream master `8e7062d`).
// `icom_get_mode_without_data` makes that the reported passband
// (`icom.c:2804-2823`); a width of 0 (command refused, or a mode the table
// does not cover) becomes the per-model nominal passband in `rig_get_mode`
// (`rig.c:3332-3337`). Callers fall back to their nominal width when this
// returns `nil`.

extension IcomCIVProtocol {

    /// Hamlib `filtericom[]` (`icom.c:1946`): SSB / CW / RTTY / PKT widths
    /// in Hz, indexed by the `0x1A 0x03` BCD value.
    static let dspFilterWidths: [Int] = [
        50, 100, 150, 200, 250, 300, 350, 400, 450, 500,
        600, 700, 800, 900, 1000, 1100, 1200, 1300, 1400, 1500,
        1600, 1700, 1800, 1900, 2000, 2100, 2200, 2300, 2400, 2500,
        2600, 2700, 2800, 2900, 3000, 3100, 3200, 3300, 3400, 3500, 3600,
    ]

    /// Radios Hamlib never asks for the filter width: `icom.c:2780-2791`
    /// (IC-910, IC-706 family, IC-756 / PRO II / PRO III, IC-R30) and
    /// `icom.c:1981-1986` (Xiegu G90).
    static let modelsWithoutDSPFilterWidth: Set<IcomRadioModel> = [
        .ic910h, .ic706, .ic706mkii, .ic706mkiig,
        .ic756, .ic756proII, .ic756proIII, .icr30, .xieguG90,
    ]

    /// Radios with Hamlib's `RIG_FUNC_RF` (twin-peak RTTY filter,
    /// `ic746.c:55`, `ic756.c:44`). With it on, Hamlib reports the RTTY
    /// filter table instead of `0x1A 0x03` (`icom.c:1962-1977`); we don't
    /// read that function, so RTTY keeps the nominal width there.
    static let modelsWithRTTYFilterFunction: Set<IcomRadioModel> = [.ic746, .ic746pro, .ic756pro]

    /// Reads the passband of the selected filter with `0x1A 0x03`.
    ///
    /// Only meaningful for the receiver/VFO the radio currently has
    /// selected: the radio reports the width of the filter in use.
    ///
    /// ```swift
    /// let mode = try await icom.getMode(vfo: .a)
    /// let width = try await icom.getPassband(for: mode) ?? 2400
    /// ```
    ///
    /// - Parameter mode: The mode the radio is in (selects the width table).
    /// - Returns: The width in Hz, or `nil` when the radio or mode has no
    ///   readable width (the caller should use its nominal passband).
    /// - Throws: `RigError` on transport failure.
    public func getPassband(for mode: Mode) async throws -> Int? {
        try await withCATTransaction {
            try await getPassbandInTransaction(for: mode)
        }
    }

    func getPassbandInTransaction(for mode: Mode) async throws -> Int? {
        guard !dspFilterWidthCommandRejected,
              !Self.modelsWithoutDSPFilterWidth.contains(radioModel) else { return nil }

        // Hamlib's mode tests (`icom.c:2023-2046`) are bit tests, so
        // PKTAM, AMN, PSK, FM and the rest fall through to "use default".
        let isAM: Bool
        switch mode {
        case .am:
            isAM = true
        case .usb, .lsb, .cw, .cwR, .dataUSB, .dataLSB:
            isAM = false
        case .rtty, .rttyR:
            guard !Self.modelsWithRTTYFilterFunction.contains(radioModel) else { return nil }
            isAM = false
        default:
            return nil
        }

        let subCommand: UInt8 = radioModel == .ic7200 ? 0x02 : 0x03
        try await sendFrame(CIVFrame(to: civAddress, command: [CIVFrame.Command.advancedSettings, subCommand]))
        let response = try await receiveFrame()

        if response.isNak {
            // Hamlib stops asking after the first refusal, except on the
            // IC-7300 / MK2 (`icom.c:1997-2003`).
            if radioModel != .ic7300 && radioModel != .ic7300mk2 {
                dspFilterWidthCommandRejected = true
            }
            return nil
        }
        // `CIVFrame.parse` keeps the sub-command in the data:
        // command `[0x1A]`, data `[sub, bcd]` (Hamlib: res_len == 3).
        guard response.command == [CIVFrame.Command.advancedSettings],
              response.data.count == 2, response.data[0] == subCommand,
              let index = Self.decodeBCDByte(response.data[1]) else { return nil }

        if isAM {
            // Hamlib rejects an AM index above 49 (`icom.c:2027-2032`).
            return index <= 49 ? (index + 1) * 200 : nil
        }
        // Hamlib clamps with `i > sizeof/sizeof` (`icom.c:2042`), which lets
        // index 41 read one past the table; we clamp at the last entry.
        return Self.dspFilterWidths[min(index, Self.dspFilterWidths.count - 1)]
    }

    /// Two-digit packed BCD (`from_bcd(buf, 2)`), or `nil` for a non-BCD nibble.
    static func decodeBCDByte(_ byte: UInt8) -> Int? {
        let high = Int(byte >> 4), low = Int(byte & 0x0F)
        guard high <= 9, low <= 9 else { return nil }
        return high * 10 + low
    }
}
