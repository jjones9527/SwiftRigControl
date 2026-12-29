import Foundation

// MARK: - Mode set with Hamlib's passband rule (IC-9100, IC-910H)
//
// Hamlib sets an Icom mode in three steps (Hamlib `ba5c3640c`):
//
// 1. `06 mode [filter]`. `rig2icom_mode` picks the filter byte from the
//    passband against the mode's normal passband, the first entry of the
//    model's filter list (`rig_passband_normal`, `rig.c:3947-3980`): no byte
//    for `RIG_PASSBAND_NORMAL` (0), FIL3 below normal, FIL2 at normal, FIL1
//    above (`frame.c:910-930`). The IC-910 never gets the byte
//    (`icom_set_mode_without_data`, `icom.c:2216-2228`).
// 2. `1A 03 nn`, the DSP filter width (`icom_set_dsp_flt`, `icom.c:2053-2160`,
//    called from `icom.c:2244`): the passband, or the normal passband for 0,
//    as `(w + 49) / 50 - 1` up to 500 Hz and `(w + 99) / 100 + 4` above (at
//    most 40) for SSB / CW / RTTY, `w / 200 - 1` for AM, nothing for FM. A
//    refusal is remembered and never retried (`icom.c:2131-2137`); no error
//    reaches the caller (`icom_set_mode_without_data` ignores it).
// 3. On radios with DATA modes (the IC-9100), `1A 06 [data, filter]`, `00 00`
//    for a voice mode (`icom.c:2532-2588`), then `1A 03 nn` again when the
//    passband is above 3 Hz and differs from the width read before the change
//    (`icom.c:2617-2627`).
//
// Measured with rigctl against a CI-V fake answering `04` with `01 01` and
// `1A 03` with `28` (2026-12-25), frames that change the radio:
//
//   IC-9100 `M USB 0`       06 01, 1A 03 28, 1A 06 00 00
//   IC-9100 `M USB 2400`    06 01 02, 1A 03 28, 1A 06 00 00
//   IC-9100 `M USB 3000`    06 01 01, 1A 03 34, 1A 06 00 00, 1A 03 34
//   IC-9100 `M CW 500`      06 03 03, 1A 03 09, 1A 06 00 00, 1A 03 09
//   IC-9100 `M AM 0`        06 02, 1A 03 29, 1A 06 00 00
//   IC-9100 `M FM 0`        06 05, 1A 06 00 00
//   IC-9100 `M PKTUSB 2400` 06 01 02, 1A 03 28, 1A 06 01 01
//   IC-910H `M USB 0`       06 01, 1A 03 27
//   IC-910H `M USB 2400`    06 01, 1A 03 28
//   IC-910H `M LSB 3000`    06 00, 1A 03 34
//   IC-910H `M CW 500`      06 03, 1A 03 09
//   IC-910H `M FM 0`        06 05
//
// `setMode(_:vfo:)` (no passband) is Hamlib's `RIG_PASSBAND_NORMAL` here,
// rigctl `M USB 0`. Through v1.6.0 every mode set on these radios sent
// `06 mm 01` (FIL1) and no `1A 03`.
//
// On the IC-9100 the mode, width and DATA flag are read first (`04`,
// `1A 03`, `1A 06`, `icom.c:2477`), as Hamlib does, and the set uses them:
// see IcomCIVProtocol+HamlibModeRead. Until 2026-12-26 nothing was read, the
// `1A 06` filter byte of a DATA mode was FIL1 and the second `1A 03` went out
// whenever the passband was above 3 Hz.
//
// Divergences:
// - Keep-the-filter (`RIG_PASSBAND_NOCHANGE`, a negative passband) sends no
//   `1A 03`; on the IC-9100 the `06` filter byte is the one read, on the
//   IC-910H there is none (it never gets one).
// - AM-N, FM-N and DATA-FM-N have no Hamlib mode on these radios; with no
//   passband they keep the FIL2 byte they had.
//
// Only these two radios follow the rule. Every other Icom keeps its explicit
// FIL1 / FIL2 byte and sends no `1A 03` on a mode set (`modeFilter(for:)`);
// the owner kept that for the hardware-verified IC-7100, IC-7600, IC-9700 and
// ID-51.

extension IcomCIVProtocol {

    /// Models whose mode set follows Hamlib's passband rule (see above).
    static let hamlibPassbandModels: Set<IcomRadioModel> = [.ic9100, .ic910h]

    /// Hamlib `RIG_PASSBAND_NORMAL`: the radio's normal passband for the mode.
    public static let normalPassband = 0

    /// Hamlib `RIG_PASSBAND_NOCHANGE`: keep the radio's current filter.
    public static let unchangedPassband = -1

    /// Sets the mode with a passband, as Hamlib's `rig_set_mode` does on the
    /// IC-9100 and IC-910H: the passband picks the `06` filter byte and sets
    /// the DSP filter width with `1A 03` (see the note at the top of
    /// `IcomCIVProtocol+HamlibPassband.swift`). On every other Icom the
    /// passband is not used and this is ``setMode(_:vfo:)``, except on an
    /// IC-9700 in satellite mode for VFO B / Sub, which follows Hamlib there
    /// (`IcomCIVProtocol+SatelliteModeMode.swift`).
    ///
    /// ```swift
    /// try await icom.setMode(.usb, passband: 2400, vfo: .a)   // 06 01 02, 1A 03 28, 1A 06 00 00
    /// try await icom.setMode(.usb, passband: IcomCIVProtocol.normalPassband, vfo: .a)
    /// ```
    ///
    /// - Parameters:
    ///   - mode: The mode.
    ///   - passband: The passband in hertz, ``normalPassband`` (0) for the
    ///     radio's normal width, or ``unchangedPassband`` (-1) to keep the
    ///     current filter.
    ///   - vfo: The VFO to set.
    /// - Throws: `RigError` when the radio rejects the mode or the DATA flag.
    public func setMode(_ mode: Mode, passband: Int, vfo: VFO) async throws {
        try await withCATTransaction {
            try await setModeInTransaction(mode, vfo: vfo, passband: passband)
        }
    }

    /// Whether `mode` goes through ``setModeWithHamlibPassband(_:passband:)``.
    func followsHamlibPassband(_ mode: Mode, dataFlagFrame: Bool) -> Bool {
        Self.hamlibPassbandModels.contains(radioModel) && (!isDataMode(mode) || dataFlagFrame)
    }

    /// Steps 1-3 above on whichever VFO the radio has selected.
    func setModeWithHamlibPassband(_ mode: Mode, passband: Int, dataFlagFrame: Bool) async throws {
        // Radios with DATA modes read first (IcomCIVProtocol+HamlibModeRead).
        let current = dataFlagFrame ? try await readModeBeforeHamlibSet() : nil
        // Keep-the-filter of the mode already set: nothing to send (rig.c:3593-3606).
        if passband < 0, let current, current.mode == mode { return }
        let base = Self.baseMode(of: mode)
        let normal = hamlibNormalPassband(base)
        var data = [try modeToIcomCode(mode)]
        if passband < 0, let current {
            data.append(current.filter)
        } else if let filter = hamlibFilterByte(mode, passband: passband, normal: normal) {
            data.append(filter)
        }
        try await sendFrame(CIVFrame(to: civAddress, command: [CIVFrame.Command.setMode], data: data))
        guard try await receiveFrame().isAck else {
            throw RigError.commandFailed("Radio rejected mode \(mode)")
        }
        let widthIndex = passband < 0 ? nil : Self.dspFilterWidthIndex(base, width: passband == 0 ? normal : passband)
        if let widthIndex { try await setDSPFilterWidthIgnoringRefusal(widthIndex) }

        guard dataFlagFrame else { return }
        let isData = isDataMode(mode)
        // The filter read, as the DATA flag's filter byte (icom.c:2541-2543).
        let kept = current.map { (1...3).contains($0.filter) ? $0.filter : CIVFrame.FilterCode.fil1 }
        let filter: UInt8 = isData ? ((1...3).contains(passband) ? UInt8(passband) : kept ?? CIVFrame.FilterCode.fil1) : 0x00
        try await sendFrame(CIVFrame(
            to: civAddress, command: [CIVFrame.Command.advancedSettings, CIVFrame.AdvancedCode.dataMode],
            data: [isData ? 0x01 : 0x00, filter]))
        guard try await receiveFrame().isAck else {
            throw RigError.commandFailed("Radio rejected data mode flag for mode \(mode)")
        }
        // Only when the width changes (icom.c:2617-2627).
        if passband > 3, let widthIndex, passband != current?.width {
            try await setDSPFilterWidthIgnoringRefusal(widthIndex)
        }
    }

    /// `rig2icom_mode`'s filter byte, or `nil` for none.
    private func hamlibFilterByte(_ mode: Mode, passband: Int, normal: Int) -> UInt8? {
        if radioModel == .ic910h { return nil }
        guard passband > 0 else {
            return passband == 0 && modeFilter(for: mode) == CIVFrame.FilterCode.fil2
                ? CIVFrame.FilterCode.fil2 : nil
        }
        if passband < normal { return 0x03 }
        return passband == normal ? 0x02 : 0x01
    }

    /// `1A 03 nn`; a NAK is remembered (as `no_1a_03_cmd`) and nothing is
    /// sent again until the next `connect`. Other replies are ignored, as
    /// Hamlib ignores the result.
    private func setDSPFilterWidthIgnoringRefusal(_ index: Int) async throws {
        guard !dspFilterWidthCommandRejected else { return }
        try await sendFrame(CIVFrame(
            to: civAddress, command: [CIVFrame.Command.advancedSettings, CIVFrame.AdvancedCode.filterWidth],
            data: Self.encodeBCD(index, digits: 2)))
        if try await receiveFrame().isNak { dspFilterWidthCommandRejected = true }
    }

    /// The voice mode Hamlib passes to `icom_set_mode_without_data`.
    static func baseMode(of mode: Mode) -> Mode {
        switch mode {
        case .dataUSB: return .usb
        case .dataLSB: return .lsb
        case .dataFM, .fmN, .dataFMN: return .fm
        case .dataAM, .amN: return .am
        default: return mode
        }
    }

    /// `rig_passband_normal`: the first filter-list entry for the mode
    /// (`ic9100.c:232-237`, `ic910.c:298-303`, `ic9700.c:397-412`), 0 when
    /// none matches.
    func hamlibNormalPassband(_ base: Mode) -> Int {
        if radioModel == .ic9700 { return RigctldCommandHandler.ic9700NormalPassband(base) }
        let ssbWidth = radioModel == .ic910h ? 2300 : 2400
        switch base {
        case .usb, .lsb, .cw, .cwR: return ssbWidth
        case .rtty, .rttyR: return radioModel == .ic910h ? 0 : 2400
        case .fm: return 15000
        case .am: return radioModel == .ic910h ? 0 : 6000
        default: return 0
        }
    }

    /// `icom_set_dsp_flt`'s width index, or `nil` when Hamlib sends none.
    static func dspFilterWidthIndex(_ base: Mode, width: Int) -> Int? {
        switch base {
        case .am:
            let index = width / 200 - 1
            return (0...99).contains(index) ? index : nil
        case .usb, .lsb, .cw, .cwR, .rtty, .rttyR:
            let width = max(width, 1)
            return min(width <= 500 ? (width + 49) / 50 - 1 : (width + 99) / 100 + 4, 40)
        default:
            return nil
        }
    }
}
