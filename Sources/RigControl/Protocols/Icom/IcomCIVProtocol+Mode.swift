import Foundation

// MARK: - Mode Control
//
// Icom radios carry DATA modes (DATA-USB / -LSB / -FM) as a flag on top
// of the voice mode, not as separate mode codes. There are two ways to
// set and read that flag, chosen per radio as Hamlib does:
//
// - `0x26` (`C_SEND_SEL_MODE`) carries VFO, mode, DATA flag and filter in
//   one frame: `0x26 [vfo, mode, data, filter]`. Used for every mode on
//   radios whose command set sets `usesSelectedVFOModeCommand` (IC-7300,
//   IC-7300MK2), matching Hamlib `icom_set_mode_x26` /
//   `icom_get_mode_x26` (`icom.c:2246-2409`).
// - `0x06 [mode, filter]` followed by `0x1A 0x06 [data, filter]`, read
//   back with `0x04` then `0x1A 0x06`. Used on every other radio with
//   DATA support (`requiresDataModeSubCommand`), matching Hamlib
//   `icom_set_mode` / `icom_get_mode` (`icom.c:2416-2660`, `2843-2990`).
//
// The IC-9700 sends VFO A / B mode as `0x26 [0x00 | 0x01, mode, data,
// filter]` on the selected band, never selecting the VFO first; see
// `IcomCIVProtocol+SelectedVFOMode.swift`.
//
// Before v1.2.19, `getMode` never sent `0x1A 0x06` and treated a `0x04`
// filter byte of `0x00` as DATA. Modern Icoms report FIL1-3 there, so
// DATA modes always read back as voice modes. And the `0x26` frame
// omitted its VFO byte.

extension IcomCIVProtocol {

    public func setMode(_ mode: Mode, vfo: VFO) async throws {
        try await withCATTransaction {
            try await setModeInTransaction(mode, vfo: vfo)
        }
    }

    /// - Parameters:
    ///   - selectingVFO: `false` acts on whatever the radio is
    ///     displaying, without selecting `vfo` first (the memory-channel
    ///     path, `IcomCIVProtocol+MemoryChannels.swift`).
    ///   - passband: Hamlib's passband (`IcomCIVProtocol+HamlibPassband.swift`);
    ///     `nil` is the normal passband. Used only by the IC-9100 / IC-910H,
    ///     and the IC-9700 in satellite mode on B / Sub.
    func setModeInTransaction(
        _ mode: Mode, vfo: VFO, selectingVFO: Bool = true, passband: Int? = nil
    ) async throws {
        if radioModel == .ic7610 {
            let side: UInt8 = (vfo == .b || vfo == .sub) ? 1 : 0
            let frame = CIVFrame(to: civAddress, command: [CIVFrame.Command.targetableMode],
                                 data: [side, try modeToIcomCode(mode), isDataMode(mode) ? 1 : 0, modeFilter(for: mode)])
            try await sendFrame(frame)
            guard try await receiveFrame().isAck else {
                throw RigError.commandFailed("Radio rejected mode \(mode)")
            }
            return
        }
        // IC-F8101 second and third DATA profiles: `1A 36 00 20`-`23`
        // (icf8101_set_mode, icf8101.c:86-97).
        if radioModel == .icf8101, let code = ICF8101CommandSet.profileCode(for: mode) {
            try await sendFrame(CIVFrame(
                to: civAddress, command: [CIVFrame.Command.advancedSettings, ICF8101CommandSet.SubCommand.setMode],
                data: [0x00, code]))
            guard try await receiveFrame().isAck else {
                throw RigError.commandFailed("Radio rejected mode \(mode)")
            }
            return
        }
        // IC-9700 in satellite mode, B / Sub: Hamlib's sequence
        // (IcomCIVProtocol+SatelliteModeMode).
        if setsModeAsHamlibInSatelliteMode(vfo: vfo) {
            try await setModeAsHamlibInSatelliteMode(mode, vfo: vfo, passband: passband, selectingVFO: selectingVFO)
            return
        }
        // IC-9700 VFO A / B: 0x26 on the selected band, see
        // IcomCIVProtocol+SelectedVFOMode.
        if let number = selectedBandModeNumber(for: vfo) {
            try await setSelectedBandMode(mode, number: number)
            return
        }
        // Select, set, select the current VFO again (IcomCIVProtocol+VFORestore).
        try await withVFOSelected(vfo, selecting: selectingVFO) {
            try await setModeOnSelectedVFO(mode, passband: passband)
        }
    }

    /// Sets `mode` on whichever VFO / band the radio has selected.
    private func setModeOnSelectedVFO(_ mode: Mode, passband: Int?) async throws {
        if followsHamlibPassband(mode, dataFlagFrame: usesDataModeFlagFrame) {
            try await setModeWithHamlibPassband(
                mode, passband: passband ?? Self.normalPassband, dataFlagFrame: usesDataModeFlagFrame)
            return
        }
        let modeCode = try modeToIcomCode(mode)
        let isData = isDataMode(mode)
        let filter = modeFilter(for: mode)

        if usesSelectedVFOModeCommandNow {
            // Every mode goes through 0x26 so that leaving a DATA mode
            // also clears the flag. Filter FIL1, as the 0x06 path sends.
            let frame = CIVFrame(
                to: civAddress,
                command: [CIVFrame.Command.targetableMode],
                data: [CIVFrame.selectedVFO, modeCode, isData ? 0x01 : 0x00,
                       filter]
            )
            try await sendFrame(frame)
            let response = try await receiveFrame()
            if response.isAck { return }
            guard response.isNak else {
                throw RigError.commandFailed("Radio rejected mode \(mode)")
            }
            // Firmware without 0x26: fall back for the rest of the
            // connection, as Hamlib does after a failed 0x26.
            selectedVFOModeCommandRejected = true
        }

        try await setModeWithDataModeFlag(mode, modeCode: modeCode, isData: isData)
    }

    public func getMode(vfo: VFO) async throws -> Mode {
        try await withCATTransaction {
            try await getModeInTransaction(vfo: vfo)
        }
    }

    /// - Parameter selectingVFO: see ``setModeInTransaction(_:vfo:selectingVFO:)``.
    func getModeInTransaction(vfo: VFO, selectingVFO: Bool = true) async throws -> Mode {
        if radioModel == .ic7610 {
            let side: UInt8 = (vfo == .b || vfo == .sub) ? 1 : 0
            try await sendFrame(CIVFrame(to: civAddress, command: [CIVFrame.Command.targetableMode], data: [side]))
            let response = try await receiveFrame()
            guard response.command == [CIVFrame.Command.targetableMode], response.data.count == 4,
                  response.data[0] == side, response.data[2] <= 3,
                  (1...3).contains(response.data[3]) else { throw RigError.invalidResponse }
            return try icomCodeToMode(response.data[1], filter: response.data[3], isData: response.data[2] != 0)
        }
        // IC-9700 VFO A / B: 0x26 on the selected band. A NAK falls through
        // to the select-and-0x04 path, which satellite mode always takes
        // (Hamlib clears the targetable flags there, `icom.c:1041-1057`).
        if !(routesVFOsToBands && commandSet.usesSelectedBandModeCommand),
           let number = selectedBandModeNumber(for: vfo),
           let mode = try await getSelectedBandMode(number: number) {
            return mode
        }
        // Select, read (including the `0x1A 0x06` DATA flag), select the
        // current VFO again (IcomCIVProtocol+VFORestore).
        return try await withVFOSelected(vfo, selecting: selectingVFO) {
            try await readModeOnSelectedVFO()
        }
    }

    /// Reads the mode of whichever VFO / band the radio has selected.
    private func readModeOnSelectedVFO() async throws -> Mode {
        if usesSelectedVFOModeCommandNow {
            let frame = CIVFrame(
                to: civAddress,
                command: [CIVFrame.Command.targetableMode],
                data: [CIVFrame.selectedVFO]
            )
            try await sendFrame(frame)
            let response = try await receiveFrame()
            if response.isNak {
                selectedVFOModeCommandRejected = true
            } else {
                // 0x26 reply: [vfo, mode, data_flag, filter]
                guard response.command == [CIVFrame.Command.targetableMode],
                      response.data.count >= 3,
                      response.data[0] == CIVFrame.selectedVFO else {
                    throw RigError.invalidResponse
                }
                let filter = response.data.count >= 4 ? response.data[3] : CIVFrame.FilterCode.fil1
                return try icomCodeToMode(
                    response.data[1],
                    filter: filter,
                    isData: response.data[2] != 0x00
                )
            }
        }

        let frame = CIVFrame(to: civAddress, command: commandSet.readModeCommand())
        try await sendFrame(frame)
        let response = try await receiveFrame()
        let modeCode = try commandSet.parseModeResponse(response)
        let filter = response.data.count >= 2 ? response.data[1] : CIVFrame.FilterCode.fil1

        // Radios whose mode codes include the DATA variants (IC-F8101).
        if radioModel == .icf8101, let raw = try? ICF8101CommandSet.modeByte(response),
           let profile = ICF8101CommandSet.profileMode(raw) {
            return profile
        }
        if let isData = commandSet.parseDataModeFlag(response) {
            return try icomCodeToMode(modeCode, filter: filter, isData: isData)
        }

        guard usesDataModeFlagFrame else {
            // Radios without DATA sub-modes: keep the pre-v1.2.19
            // reading, where filter byte 0x00 marks the legacy
            // `0x06 [mode, 0x00]` DATA shorthand. AM is left out: that
            // shorthand never covered AM, and DATA-AM is newer.
            return try icomCodeToMode(
                modeCode,
                filter: filter,
                isData: filter == CIVFrame.FilterCode.data && modeCode != CIVFrame.ModeCode.am
            )
        }

        // Only these base modes have a DATA variant (icom.c:2904-2910).
        let dataCapable: Set<UInt8> = [
            CIVFrame.ModeCode.usb, CIVFrame.ModeCode.lsb,
            CIVFrame.ModeCode.fm, CIVFrame.ModeCode.am,
        ]
        guard dataCapable.contains(modeCode) else {
            return try icomCodeToMode(modeCode, filter: filter)
        }
        let flag = try await readDataModeFlag()
        return try icomCodeToMode(modeCode, filter: filter, isData: flag.dataMode != 0x00)
    }

    // MARK: - DATA flag helpers

    /// Whether `0x26` is in use for this connection.
    private var usesSelectedVFOModeCommandNow: Bool {
        commandSet.usesSelectedVFOModeCommand && !selectedVFOModeCommandRejected
    }

    /// Whether DATA is set with `0x06` + `0x1A 0x06` and read with
    /// `0x1A 0x06`: radios built that way, and `0x26` radios after a NAK.
    private var usesDataModeFlagFrame: Bool {
        commandSet.requiresDataModeSubCommand
            || (commandSet.usesSelectedVFOModeCommand && selectedVFOModeCommandRejected)
    }

    /// Sets the mode with `0x06`, then (on radios with DATA sub-modes)
    /// sets or clears the DATA flag with `0x1A 0x06`.
    private func setModeWithDataModeFlag(_ mode: Mode, modeCode: UInt8, isData: Bool) async throws {
        let flagFrame = usesDataModeFlagFrame

        // Radios with neither 0x26 nor 0x1A 0x06 keep the legacy
        // `0x06 [mode, 0x00]` shorthand from `setDataModeCommand`.
        let commandData: (command: [UInt8], data: [UInt8])
        if isData && !flagFrame {
            commandData = commandSet.setDataModeCommand(mode: modeCode)
        } else if let standard = commandSet as? StandardIcomCommandSet {
            commandData = standard.setModeCommand(mode: modeCode, filter: modeFilter(for: mode))
        } else {
            commandData = commandSet.setModeCommand(mode: modeCode)
        }
        let (command, data) = commandData

        let frame = CIVFrame(to: civAddress, command: command, data: data)
        try await sendFrame(frame)
        let response = try await receiveFrame()

        guard response.isAck else {
            throw RigError.commandFailed("Radio rejected mode \(mode)")
        }

        guard flagFrame else { return }

        // The base mode set above only sets USB / LSB / FM; without this
        // follow-up the radio stays in voice mode even when DATA was
        // requested (and vice versa).
        //
        // When ENTERING a data mode: send [0x01, FIL1].
        // When LEAVING data mode (or setting any non-data mode):
        // both bytes MUST be 0 — per Hamlib `icom_set_mode`
        // (icom.c:2563): "the only good combo possible
        // according to manual". IC-7600 returns NAK otherwise.
        let dataModeFlag: UInt8 = isData ? 0x01 : 0x00
        let filterByte: UInt8   = isData ? CIVFrame.FilterCode.fil1 : 0x00
        let dataModeFrame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.advancedSettings, CIVFrame.AdvancedCode.dataMode],
            data: [dataModeFlag, filterByte]
        )
        try await sendFrame(dataModeFrame)
        let dataModeResponse = try await receiveFrame()
        guard dataModeResponse.isAck else {
            throw RigError.commandFailed("Radio rejected data mode flag for mode \(mode)")
        }
    }

    /// Reads the DATA flag with `0x1A 0x06`.
    ///
    /// `CIVFrame.parse` doesn't split a sub-command off `0x1A`, so the
    /// reply parses as command `[0x1A]`, data `[0x06, flag, filter]`.
    /// Some radios omit the filter byte (Hamlib accepts one or two value
    /// bytes, `icom.c:2933-2952`); it reads as `0x00` then.
    ///
    /// - Returns: The DATA flag (`0x00` off, `0x01`-`0x03` DATA1-3) and
    ///   the filter byte.
    internal func readDataModeFlag() async throws -> (dataMode: UInt8, filter: UInt8) {
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.advancedSettings, CIVFrame.AdvancedCode.dataMode]
        )
        try await sendFrame(frame)
        let response = try await receiveFrame()

        guard response.command == [CIVFrame.Command.advancedSettings],
              response.data.count >= 2, response.data.count <= 3,
              response.data[0] == CIVFrame.AdvancedCode.dataMode else {
            throw RigError.invalidResponse
        }
        return (dataMode: response.data[1],
                filter: response.data.count == 3 ? response.data[2] : 0x00)
    }

    // MARK: - Mode code mapping

    /// Converts a Mode enum to an Icom mode code byte (CI-V command 0x06 first data byte).
    ///
    /// Data modes (DATA-USB, DATA-LSB, DATA-FM) share their mode byte with the equivalent
    /// voice mode; the DATA flag travels separately (see the top of this file).
    /// FM-Narrow also shares the FM mode byte; filter selection controls bandwidth.
    internal func modeToIcomCode(_ mode: Mode) throws -> UInt8 {
        switch mode {
        case .lsb:     return CIVFrame.ModeCode.lsb
        case .usb:     return CIVFrame.ModeCode.usb
        case .am:      return CIVFrame.ModeCode.am
        case .cw:      return CIVFrame.ModeCode.cw
        case .cwR:     return CIVFrame.ModeCode.cwR
        case .rtty:    return CIVFrame.ModeCode.rtty
        case .rttyR:   return CIVFrame.ModeCode.rttyR
        case .fm:      return CIVFrame.ModeCode.fm
        case .fmN:     return CIVFrame.ModeCode.fm   // FM-Narrow uses same code; filter controls bandwidth
        case .wfm:     return CIVFrame.ModeCode.wfm
        // DATA flag sent separately (0x26 or 0x1A 0x06). The IC-7800 writes
        // PKTUSB / PKTLSB with the PSK / PSK-R byte, as Hamlib does
        // (frame.c:813-831, 8fbfedd; `rigctl M PKTUSB 0` sends
        // `26 01 12 01 01`), so a PSK read (12 → DATA-USB) writes back as PSK.
        case .dataLSB: return radioModel == .ic7800 ? CIVFrame.ModeCode.pskR : CIVFrame.ModeCode.lsb
        case .dataUSB: return radioModel == .ic7800 ? CIVFrame.ModeCode.psk : CIVFrame.ModeCode.usb
        case .dataFM:  return CIVFrame.ModeCode.fm   // DATA flag sent separately (0x26 or 0x1A 0x06)
        case .dataAM:  return CIVFrame.ModeCode.am   // icom.c:2508-2511: AM + DATA flag
        case .dstar:   return CIVFrame.ModeCode.dstar
        case .amN:     return CIVFrame.ModeCode.am
        // frame.c:805-863 (`rig2icom`), icom_defs.h:126-136.
        case .psk:     return CIVFrame.ModeCode.psk
        case .pskR:    return CIVFrame.ModeCode.pskR
        case .amSync:  return CIVFrame.ModeCode.amSync
        case .p25:     return CIVFrame.ModeCode.p25
        case .dpmr:    return CIVFrame.ModeCode.dpmr
        case .nxdnVN:  return CIVFrame.ModeCode.nxdnVN
        case .nxdnN:   return CIVFrame.ModeCode.nxdnN
        case .dcr:     return CIVFrame.ModeCode.dcr
        case .dataFMN, .c4fm, .dataUSB2, .dataUSB3, .dataLSB2, .dataLSB3:
            // The IC-F8101's DATA profiles are sent by `setModeInTransaction`.
            throw RigError.unsupportedOperation("Mode \(mode) is not representable by Icom CI-V")
        }
    }

    /// Returns true for DATA-USB, DATA-LSB, DATA-FM and DATA-AM.
    internal func isDataMode(_ mode: Mode) -> Bool {
        switch mode {
        case .dataLSB, .dataUSB, .dataFM, .dataAM: return true
        default: return false
        }
    }

    /// Radios whose `0x04` / `0x06` filter byte selects AM-N / FM-N
    /// (`02 02`, `05 02`) rather than a FIL1-3 IF passband.
    ///
    /// Hamlib (upstream master `8e7062d`) reports AMN / FMN from filter
    /// `0x02` only on the IC-R30 (`frame.c:955-985`, `icom2rig`) and the
    /// ID-5100 (`id5100.c:198-240`, its own set/get mode). Every other
    /// Icom reports plain AM / FM whatever FIL1-3 is selected, so an
    /// IC-7100 on FIL2 is AM, not AM-N.
    ///
    /// Divergence: the ID-52 PLUS is also listed. Hamlib uses the generic
    /// `icom_get_mode` for it (`id52plus.c:206`) and would report FM with
    /// a narrow passband, but its own header (`id52plus.c:36`, from
    /// Icom's ID-52A/E PLUS CI-V guide) names `05 02` FM-N and `02 02`
    /// AM-N. The handheld has no selectable IF filters, so the byte is a
    /// mode selector, as on the ID-5100.
    ///
    /// v1.3.0 through v1.4.1 applied the narrow reading to every Icom, so
    /// an IC-7100 / IC-7600 / IC-9700 on FIL2 read AM-N / FM-N.
    static let filterSelectsNarrowModeModels: Set<IcomRadioModel> = [.icr30, .id5100, .id52Plus]

    /// Whether this radio's filter byte `0x02` means AM-N / FM-N.
    internal var filterSelectsNarrowMode: Bool {
        Self.filterSelectsNarrowModeModels.contains(radioModel)
    }

    /// The `0x06` / `0x26` filter byte for `mode`: FIL2 for the narrow
    /// modes, FIL1 otherwise. On the radios in
    /// ``filterSelectsNarrowModeModels`` FIL2 is the narrow mode itself;
    /// elsewhere it is the narrower IF filter, the nearest thing to a
    /// narrow mode, and reads back as plain AM / FM (as in Hamlib).
    ///
    /// Divergence (deliberate): we always send an explicit filter byte on
    /// mode set. Since Hamlib issue #2149, a mode set without a width
    /// (`RIG_PASSBAND_NOCHANGE`) keeps the rig's current filter instead:
    /// `icom_set_mode_without_data` sends the cached `priv->filter`
    /// (`icom.c:2205-2208`), the `0x26` path drops the filter byte
    /// (`buf_len = 1`, `icom.c:2337-2392`), and the `0x1A 0x06` DATA
    /// follow-up resends `priv->filter` ("Do not change the current
    /// filter", `icom.c:2541-2543`), all at Hamlib `814b01163`. We keep
    /// FIL1 / FIL2 so the filter after a mode change is predictable,
    /// whatever the operator last chose on the front panel. Except on the
    /// IC-9100 / IC-910H, which follow Hamlib's passband rule
    /// (`IcomCIVProtocol+HamlibPassband.swift`).
    internal func modeFilter(for mode: Mode) -> UInt8 {
        switch mode {
        case .amN, .fmN, .dataFMN: return CIVFrame.FilterCode.fil2
        default: return CIVFrame.FilterCode.fil1
        }
    }

    /// Converts an Icom mode code to a Mode enum.
    ///
    /// The `isData` flag comes from the `0x26` data byte, the `0x1A 0x06`
    /// DATA flag, or (on radios without DATA sub-modes) a `0x04` filter
    /// byte of `0x00`.
    internal func icomCodeToMode(
        _ code: UInt8,
        filter: UInt8 = CIVFrame.FilterCode.fil1,
        isData: Bool = false
    ) throws -> Mode {
        switch code {
        case CIVFrame.ModeCode.lsb:
            return isData ? .dataLSB : .lsb
        case CIVFrame.ModeCode.usb:
            return isData ? .dataUSB : .usb
        case CIVFrame.ModeCode.am:
            // AM with the DATA flag is Hamlib PKTAM (icom.c:2976). Through
            // v1.3.1 we dropped the flag and reported plain AM.
            if isData { return .dataAM }
            return filterSelectsNarrowMode && filter == CIVFrame.FilterCode.fil2 ? .amN : .am
        case CIVFrame.ModeCode.cw:
            return .cw
        case CIVFrame.ModeCode.cwR:
            return .cwR
        case CIVFrame.ModeCode.rtty:
            return .rtty
        case CIVFrame.ModeCode.rttyR:
            return .rttyR
        case CIVFrame.ModeCode.fm:
            // FIL1-3 is passband, not mode, except on the narrow-mode
            // radios (see `filterSelectsNarrowModeModels`).
            let narrow = filterSelectsNarrowMode && filter == CIVFrame.FilterCode.fil2
            if isData { return narrow ? .dataFMN : .dataFM }
            return narrow ? .fmN : .fm
        case CIVFrame.ModeCode.wfm:
            return .wfm
        case CIVFrame.ModeCode.dstar:
            return .dstar
        // frame.c:966-1028 (`icom2rig`). The IC-7800 reports its PSK modes
        // as PKTUSB / PKTLSB in Hamlib (frame.c:999-1012); so do we.
        case CIVFrame.ModeCode.psk:
            return radioModel == .ic7800 ? .dataUSB : .psk
        case CIVFrame.ModeCode.pskR:
            return radioModel == .ic7800 ? .dataLSB : .pskR
        case CIVFrame.ModeCode.amSync:
            return .amSync
        case CIVFrame.ModeCode.p25:
            return .p25
        case CIVFrame.ModeCode.dpmr:
            return .dpmr
        case CIVFrame.ModeCode.nxdnVN:
            return .nxdnVN
        case CIVFrame.ModeCode.nxdnN:
            return .nxdnN
        case CIVFrame.ModeCode.dcr:
            return .dcr
        default:
            throw RigError.invalidResponse
        }
    }
}
