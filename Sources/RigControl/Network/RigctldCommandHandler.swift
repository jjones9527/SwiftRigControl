import Foundation

/// Handles rigctld commands by executing them on a RigController.
///
/// This actor bridges the rigctld protocol to SwiftRigControl's RigController,
/// translating protocol commands into rig operations and formatting responses.
///
/// ## Usage
/// ```swift
/// let handler = RigctldCommandHandler(rigController: rig)
/// let response = await handler.handle(.getFrequency)
/// ```
public actor RigctldCommandHandler {
    /// The rig controller to execute commands on. Module-visible
    /// (not `private`) so extension files in the same module —
    /// e.g. `RigctldCommandHandler+LevelControl.swift` — can reach
    /// it.
    let rigController: RigController

    /// Daemon-wide `\set_lock_mode` value, shared by every client of this
    /// handler like Hamlib rigctld's static `lock_mode`. Starts unlocked.
    private var lockMode = 0

    /// Whether `w` / `W` (raw bytes to the radio) are served; see
    /// ``RigControlServer/allowsRawCommands``.
    public nonisolated let allowsRawCommands: Bool

    /// Initialize with a rig controller
    ///
    /// ```swift
    /// // Serve w/W (raw CAT bytes) to trusted clients; refused by default.
    /// let handler = RigctldCommandHandler(rigController: rig, allowsRawCommands: true)
    /// ```
    ///
    /// - Parameters:
    ///   - rigController: The rig controller to execute commands on
    ///   - allowsRawCommands: Serve `w` / `W`, which send arbitrary bytes to
    ///     the radio (default `false`, unlike Hamlib `rigctld`, which always
    ///     serves them). When `false` they answer `RPRT -11`.
    public init(rigController: RigController, allowsRawCommands: Bool = false) {
        self.rigController = rigController
        self.allowsRawCommands = allowsRawCommands
    }

    /// Handle a rigctld command
    ///
    /// - Parameter command: The command to execute
    /// - Returns: Response for the command
    public func handle(_ command: RigctldCommand) async -> RigctldResponse {
        // No VFO token is Hamlib's RIG_VFO_CURR: on Icom, no `07` select
        // for an operation on the current VFO (IcomCIVProtocol+VFORestore).
        await CurrentVFORequest.$isActive.withValue(Self.requestedVFO == nil) {
            await handleInScope(command)
        }
    }

    private func handleInScope(_ command: RigctldCommand) async -> RigctldResponse {
        // `T 0` skips the rigctld command queue and runs even if this task
        // was cancelled: an unkey must not wait behind another client's
        // composite command (`h` can take many transactions) or be dropped.
        // The CAT gate still keeps it from splitting another frame.
        if case .setPTT(false) = command {
            do {
                return try await executeCommand(command)
            } catch let error as RigError {
                return mapRigError(error, command: command)
            } catch {
                return .error(.internalError, command: command)
            }
        }
        await rigController.acquireRigctldCommand()
        let response: RigctldResponse
        if Task.isCancelled {
            response = .error(.internalError, command: command)
        } else {
            do {
                response = try await executeCommand(command)
            } catch let error as RigError {
                response = mapRigError(error, command: command)
            } catch is VFONotTargetable {
                response = .error(.vfoNotTargetable, command: command)
            } catch {
                response = .error(.internalError, command: command)
            }
        }
        await rigController.releaseRigctldCommand()
        return response
    }

    /// Runs a command from inside one that already holds the rig gate.
    ///
    /// `handle` takes a non-reentrant gate, so composite commands such as
    /// `h` (get_channel) must read their parts through this instead.
    func handleNested(_ command: RigctldCommand) async -> RigctldResponse {
        do {
            return try await executeCommand(command)
        } catch let error as RigError {
            return mapRigError(error, command: command)
        } catch is VFONotTargetable {
            return .error(.vfoNotTargetable, command: command)
        } catch {
            return .error(.internalError, command: command)
        }
    }

    /// Whether `M` / `X` pass their passband to the radio: the IC-9100 and
    /// IC-910H, whose mode set follows Hamlib's passband rule
    /// (`IcomCIVProtocol+HamlibPassband.swift`). Every other radio keeps the
    /// mode set it had and ignores the passband.
    private func followsHamlibPassband() async -> Bool {
        guard let icom = await rigController.rawProtocol as? IcomCIVProtocol else { return false }
        return IcomCIVProtocol.hamlibPassbandModels.contains(icom.radioModel)
    }

    // A current-VFO mode command cannot safely serve rigctld's VFO-B
    // split mode request until receive-VFO switching and restoration exist.
    private func supportsDirectSplitMode() async -> Bool {
        let proto = await rigController.rawProtocol
        if let yaesu = proto as? YaesuCATProtocol {
            return yaesu.quirks.hasTargetableMode || yaesu.quirks.supportsReceiveVFOSelection
                || yaesu.receiverSettingsModel == .ft891
        }
        if proto is KenwoodProtocol {
            return true
        }
        if proto is QRPLabsQMXProtocol {
            // One MD is shared by both VFOs, so the controller's `.b` mode
            // path serves split mode without switching VFO (Hamlib fa018a65c,
            // qmx.c:293-321 and RIG_TARGETABLE_MODE at qmx.c:628@c615128f2).
            return true
        }
        if let elecraft = proto as? ElecraftProtocol {
            return elecraft.family == .k3
        }
        if let icom = proto as? IcomCIVProtocol {
            // 26 01, XCHG or select-and-restore (icom_set_split_mode).
            return await icom.supportsSplitModeTargeting
        }
        return true
    }

    // MARK: - Command Execution

    func executeCommand(_ command: RigctldCommand) async throws -> RigctldResponse {
        switch command {
        // Frequency control
        case .setFrequency(let hz):
            try await rigController.setFrequency(hz, vfo: await targetVFO())
            return .ok(command: command)

        case .getFrequency:
            let freq = try await rigController.frequency(vfo: await targetVFO(), cached: false)
            return .frequency(freq, command: command)

        // Mode control
        case .setMode(let modeStr, let passband):
            let mode = try parseMode(modeStr)
            if let passband, await followsHamlibPassband() {
                try await rigController.setMode(mode, passband: passband, vfo: await targetVFO())
            } else {
                try await rigController.setMode(mode, vfo: await targetVFO())
            }
            return .ok(command: command)

        case .getMode:
            let vfo = await targetVFO()
            let mode = try await rigController.mode(vfo: vfo, cached: false)
            let passband = await passband(for: mode, vfo: vfo)
            return .mode(formatMode(mode), passband: passband, command: command)

        // VFO control
        case .setVFO(let vfoStr):
            if let (band, vfo) = Self.bandVFOTokens[vfoStr] {
                try await selectBandVFO(band: band, vfo: vfo, token: vfoStr)
                return .ok(command: command)
            }
            let vfo = try parseVFO(vfoStr)
            try await rigController.selectVFO(vfo)
            return .ok(command: command)

        case .getVFO:
            // Hamlib rig_get_vfo: backend readback, else the last set_vfo.
            return .vfo(try await rigController.currentVFO().rigctldName, command: command)

        // PTT control
        case .setPTT(let enabled):
            try await rigController.setPTT(enabled)
            return .ok(command: command)

        case .getPTT:
            let ptt = try await rigController.isPTTEnabled()
            return .ptt(ptt, command: command)

        case .getDCD:
            // ARG_NOVFO: always RIG_VFO_CURR (rigctl_parse.c:442).
            let active = try await rigController.dcd(vfo: await currentReceiverVFO())
            return RigctldResponse(data: [active ? "1" : "0"], command: command,
                                   suppressRPRTTrailer: true)

        case .setReceiverSetting(let setting, let value, let vfo):
            try await rigController.setReceiverSetting(setting, value: value,
                                                       vfo: await receiverSettingVFO(vfo))
            return .ok(command: command)

        case .getReceiverSetting(let setting, let vfo):
            let value = try await rigController.receiverSetting(setting, vfo: await receiverSettingVFO(vfo))
            let text = setting == .repeaterShift ? (value == 0 ? "None" : value < 0 ? "-" : "+") : String(value)
            return RigctldResponse(data: [text], command: command, suppressRPRTTrailer: true)

        // Split operation
        case .setSplitVFO(let enabled, let requestedTX):
            if let requestedTX {
                let target = try parseVFO(requestedTX)
                // The current bridge exposes the legacy A/Main RX, B/Sub TX
                // split path. Reverse split is not implemented. Hamlib ignores
                // the TX argument when disabling split (RX and TX are joined).
                // IC-9100 / IC-910H: Hamlib `ba5c3640c` answers `S 1 VFOA`
                // with a satellite-mode read (`16 5A` / `1A 07`) and `0F 01`,
                // Main or Sub selected (rigctl against a CI-V fake,
                // 2026-12-25): `rig_set_split_vfo` leaves RX as the current
                // VFO (`rig.c:6539-6582`) and `icom_set_split_vfo` sends
                // `0F 01` (icom.c:6913-7011). On other Icoms it is a reverse
                // split (`07 01`, `0F 01` on the IC-7300), still refused here.
                let icom = await rigController.rawProtocol as? IcomCIVProtocol
                let icomIgnoresTX = target == .a && (icom?.radioModel == .ic9100 || icom?.radioModel == .ic910h)
                if enabled && target != .b && target != .sub && !icomIgnoresTX {
                    throw RigError.unsupportedOperation("Requested split TX VFO is not implemented")
                }
            }
            let caps = await rigController.capabilities
            if caps.hasSplit {
                try await rigController.setSplit(enabled)
                return .ok(command: command)
            } else {
                return .error(.notSupported, command: command)
            }

        case .getSplitVFO:
            let caps = await rigController.capabilities
            if caps.hasSplit {
                if let elecraft = await rigController.rawProtocol as? ElecraftProtocol {
                    let routing = try await elecraft.getSplitRouting()
                    let txVFO = routing.txVFO == .b ? "VFOB" : "VFOA"
                    return .splitVFO(enabled: routing.enabled, txVFO: txVFO, command: command)
                }
                if let kenwood = await rigController.rawProtocol as? KenwoodProtocol {
                    let routing = try await kenwood.getSplitRouting()
                    let ts570 = kenwood.splitProfile == .ts570
                    let txVFO = ts570 && !routing.enabled ? "currVFO" : routing.txVFO.rigctldName
                    return .splitVFO(enabled: routing.enabled, txVFO: txVFO, command: command)
                }
                if let yaesu = await rigController.rawProtocol as? YaesuCATProtocol {
                    let routing = try await yaesu.getSplitRouting()
                    let txVFO = routing.txVFO.rigctldName
                    return .splitVFO(enabled: routing.enabled, txVFO: txVFO, command: command)
                }
                if let qmx = await rigController.rawProtocol as? QRPLabsQMXProtocol {
                    // FT is the TX VFO, B on simplex B (qmx.c:426-446@c615128f2).
                    let routing = try await qmx.getSplitRouting()
                    return .splitVFO(enabled: routing.enabled, txVFO: routing.txVFO.rigctldName,
                                     command: command)
                }
                let split = try await rigController.isSplitEnabled()
                // Per backend (RigctldCommandHandler+SplitVFOName).
                return .splitVFO(enabled: split, txVFO: await genericSplitTXVFOName(enabled: split),
                                 command: command)
            } else {
                return .error(.notSupported, command: command)
            }

        // RIT / XIT. Hamlib's offset of 0 resets the clarifier; we turn
        // it off. `j` / `z` report the offset, 0 when off.
        case .setRIT(let hz):
            try await requireCurrentVFOTarget()
            // FT-817 family: set_rit writes the offset alone, 0 included
            // (ft817.c:1916); `U RIT` is the switch.
            if let portable = await rigController.rawProtocol as? YaesuPortableCAT {
                try await portable.setClarifierOffset(hz)
                return .ok(command: command)
            }
            try await rigController.setRIT(hz == 0 ? .disabled : RITXITState(enabled: true, offset: hz))
            return .ok(command: command)

        case .getRIT:
            try await requireCurrentVFOTarget()
            let state = try await rigController.getRIT(cached: false)
            return RigctldResponse(value: String(state.enabled ? state.offset : 0), command: command)

        case .setXIT(let hz):
            try await requireCurrentVFOTarget()
            try await rigController.setXIT(hz == 0 ? .disabled : RITXITState(enabled: true, offset: hz))
            return .ok(command: command)

        case .getXIT:
            try await requireCurrentVFOTarget()
            let state = try await rigController.getXIT(cached: false)
            return RigctldResponse(value: String(state.enabled ? state.offset : 0), command: command)

        case .setSplitFrequency(let hz):
            let caps = await rigController.capabilities
            if caps.hasSplit {
                try await rigController.setRigctldSplitFrequency(hz)
                return .ok(command: command)
            } else {
                return .error(.notSupported, command: command)
            }

        case .getSplitFrequency:
            let caps = await rigController.capabilities
            if caps.hasSplit {
                let freq = try await rigController.frequency(vfo: try await rigController.rigctldTransmitVFO(), cached: false)
                return .frequency(freq, command: command)
            } else {
                return .error(.notSupported, command: command)
            }

        case .setSplitMode(let modeStr, let passband):
            let caps = await rigController.capabilities
            if caps.hasSplit {
                guard await supportsDirectSplitMode() else {
                    return .error(.notSupported, command: command)
                }
                let mode = try parseMode(modeStr)
                if let yaesu = await rigController.rawProtocol as? YaesuCATProtocol {
                    try await yaesu.setSplitMode(mode)
                } else if let kenwood = await rigController.rawProtocol as? KenwoodProtocol {
                    try await kenwood.setSplitMode(mode)
                } else if let icom = await rigController.rawProtocol as? IcomCIVProtocol {
                    let passband = await followsHamlibPassband() ? passband : nil
                    try await icom.setSplitMode(mode, passband: passband, selectedVFO: rigController.currentVFO())
                } else if let elecraft = await rigController.rawProtocol as? ElecraftProtocol,
                          elecraft.model == .k4 {
                    // VFO B mode, keeping split (Hamlib 5ea476381 k4_set_split_mode).
                    try await elecraft.setK4SplitMode(mode)
                } else {
                    try await rigController.setMode(mode, vfo: .b)
                }
                return .ok(command: command)
            } else {
                return .error(.notSupported, command: command)
            }

        case .getSplitMode:
            let caps = await rigController.capabilities
            if caps.hasSplit {
                guard await supportsDirectSplitMode() else {
                    return .error(.notSupported, command: command)
                }
                let mode: Mode
                if let yaesu = await rigController.rawProtocol as? YaesuCATProtocol {
                    mode = try await yaesu.getSplitMode()
                } else if let kenwood = await rigController.rawProtocol as? KenwoodProtocol {
                    mode = try await kenwood.getSplitMode()
                } else if let icom = await rigController.rawProtocol as? IcomCIVProtocol {
                    mode = try await icom.getSplitMode(selectedVFO: rigController.currentVFO())
                } else {
                    mode = try await rigController.mode(vfo: .b, cached: false)
                }
                let passband = defaultPassband(for: mode)
                return .mode(formatMode(mode), passband: passband, command: command)
            } else {
                return .error(.notSupported, command: command)
            }

        // Power conversion
        case .power2mW(let power, let frequency, let mode):
            // Per model, as Hamlib rig_power2mW and its backends compute it
            // (RigctldCommandHandler+PowerConversion.swift).
            return try await powerToMilliwatts(power, frequency: frequency, mode: mode, command: command)

        case .mW2power(let powerMW, let frequency, let mode):
            return try await milliwattsToPower(powerMW, frequency: frequency, mode: mode, command: command)

        // Level commands
        case .setLevel(let name, let value):
            try await requireCurrentVFOTarget()
            return try await setLevel(name: name, value: value, command: command)

        case .getLevel(let name):
            // QMX levels (SWR, power meter) are global: Hamlib fa018a65c marks
            // them RIG_TARGETABLE_LEVEL (qmx.c:627-628@c615128f2), so a VFO-B
            // read during split is answered rather than rejected.
            if !(await rigController.rawProtocol is QRPLabsQMXProtocol) {
                try await requireCurrentVFOTarget()
            }
            return try await getLevel(name: name, command: command)

        // Radio parameters (Hamlib RIG_PARM_*)
        case .setParm(let name, let value):
            return try await setParm(name: name, value: value, command: command)

        case .getParm(let name):
            return try await getParm(name: name, command: command)

        case .setChannel(let target, let body):
            return try await setChannel(target: target, body: body, command: command)

        case .getChannel(let target, let readOnly):
            return try await getChannel(target: target, readOnly: readOnly, command: command)

        // Memory channel selection (rig_set_mem / rig_get_mem)
        case .setMem(let channel):
            try await rigController.selectMemoryChannel(channel, vfo: Self.requestedVFO)
            return .ok(command: command)

        case .getMem:
            let channel = try await rigController.selectedMemoryChannel(vfo: Self.requestedVFO)
            return RigctldResponse(value: String(channel), command: command)

        // Radio clock
        case .setClock(let stamp):
            return try await setClock(stamp, command: command)

        case .getClock:
            return try await getClock(command: command)

        // Power state
        case .setPowerStat(let on):
            try await rigController.setPowerState(on)
            return .ok(command: command)

        case .getPowerStat:
            let on = try await rigController.getPowerState()
            return RigctldResponse(value: on ? "1" : "0", command: command)

        // Mode lock is daemon state, never radio I/O: one handler serves
        // every client of a RigControlServer, as Hamlib's static lock_mode.
        case .setLockMode(let lock):
            lockMode = lock
            return .ok(command: command)

        case .getLockMode:
            return RigctldResponse(value: String(lockMode), command: command)

        // Information commands
        case .dumpCapabilities:
            return await dumpCapabilities()

        case .dumpState:
            return await dumpState()

        case .checkVFO:
            // Without a session (direct handler use) report Hamlib rigctld's
            // default; RigControlServer answers from the connection's vfo_opt.
            return RigctldResponse(value: "0", command: command)

        case .setVFOOpt:
            // Session state; a bare handler accepts it without effect.
            return .ok(command: command)

        case .getInfo, .getVFOInfo, .getVFOList, .setSplitFreqMode, .getSplitFreqMode,
             .transceive, .clientVersion, .unsupported:
            return try await executeSessionCommand(command)

        case .getModes, .getModeBandwidths:
            return await executeModeCommand(command)

        case .sendCommand:
            return await sendRawCommand(command)

        // Protocol control
        case .setExtendedResponse:
            // This is handled at the session level, not here
            return .ok(command: command)

        case .quit:
            // This is handled at the session level
            return .ok(command: command)

        // Function toggles (Phase 4.5)
        case .setFunc(let name, let enabled):
            try await requireCurrentVFOTarget()
            return try await setFunc(name: name, enabled: enabled, command: command)

        case .setFuncValue(let name, let value):
            try await requireCurrentVFOTarget()
            guard name.uppercased() == "DSQL", let radio = await rigController.rawProtocol as? IcomCIVProtocol else {
                throw RigError.unsupportedOperation("Unsupported multi-state function")
            }
            try await radio.setDigitalSquelchMode(value)
            return .ok(command: command)

        case .getFunc(let name):
            try await requireCurrentVFOTarget()
            return try await getFunc(name: name, command: command)

        // Antenna selection (Phase 4.5)
        case .setAntenna(let antenna, let option):
            return try await setAntennaResponse(antenna: antenna, option: option, vfo: nil, command: command)
        case .setAntennaForVFO(let vfo, let antenna, let option):
            return try await setAntennaResponse(antenna: antenna, option: option, vfo: vfo, command: command)
        case .getAntenna(let antenna):
            return try await getAntennaResponse(antenna: antenna, vfo: nil, command: command)
        case .getAntennaForVFO(let vfo, let antenna):
            return try await getAntennaResponse(antenna: antenna, vfo: vfo, command: command)

        // Scanning (Phase 4.5)
        case .scan(let function, let channel):
            return try await runScan(function: function, channel: channel, command: command)

        // CW (Phase 4.5)
        case .sendMorse(let text):
            // Hamlib's rig_send_morse refuses unless the radio is in CW or
            // CW-R (rig.c:7536-7545, -RIG_EINVAL), so a client can't key CW
            // from SSB. RigController.sendCW itself doesn't check.
            let mode = try await rigController.mode(vfo: await currentReceiverVFO(), cached: false)
            guard mode == .cw || mode == .cwR else {
                return .error(.invalidParam, command: command)
            }
            try await rigController.sendCW(text)
            return .ok(command: command)

        case .stopMorse:
            try await rigController.stopCW()
            return .ok(command: command)

        // VFO operations (v1.1)
        case .vfoOp(let op):
            return try await runVFOOp(op: op, command: command)
        }
    }

    // MARK: - Mode Conversion

    func parseMode(_ modeStr: String) throws -> Mode {
        let normalized = modeStr.uppercased()

        // Hamlib's mode_str[] (misc.c:460-480) also accepts the dashed
        // spellings: CW-R, RTTY-R, LSB-D, USB-D and FM-D. It prints PKTFM
        // as FM-D, so newer clients echo that back. We still print PKTFM,
        // which every Hamlib version parses. AM-D / PKTAM is .dataAM
        // (misc.c:463, 490).
        switch normalized {
        case "LSB": return .lsb
        case "USB": return .usb
        case "CW", "CWL": return .cw
        case "CWR", "CW-R", "CWU": return .cwR
        case "AM": return .am
        case "AMN", "AM-N": return .amN
        case "FM": return .fm
        case "FMN": return .fmN
        case "WFM": return .wfm
        case "RTTY", "RTTYL": return .rtty
        case "RTTYR", "RTTY-R", "RTTYU": return .rttyR
        case "PKTLSB", "LSB-D", "DATA-LSB", "DATALSB": return .dataLSB
        case "PKTUSB", "USB-D", "DATA-USB", "DATAUSB": return .dataUSB
        case "PKTFM", "FM-D", "DATA-FM", "DATAFM": return .dataFM
        case "PKTFMN", "DATA-FMN", "DATA-FM-N", "DATAFMN": return .dataFMN
        case "PKTAM", "AM-D", "DATA-AM", "DATAAM": return .dataAM
        case "C4FM": return .c4fm
        case "D-STAR", "DSTAR", "DV": return .dstar
        // misc.c:475-512 (rig_strrmode names).
        case "PSK": return .psk
        case "PSKR", "PSK-R": return .pskR
        case "AMS", "AM-S": return .amSync
        case "P25": return .p25
        case "DPMR": return .dpmr
        case "NXDN-VN", "NXDNVN": return .nxdnVN
        case "NXDN-N", "NXDNN": return .nxdnN
        case "DCR": return .dcr
        // IC-F8101 DATA profiles; D1 is the ordinary DATA mode.
        case "USBD1": return .dataUSB
        case "LSBD1": return .dataLSB
        case "USBD2": return .dataUSB2
        case "USBD3": return .dataUSB3
        case "LSBD2": return .dataLSB2
        case "LSBD3": return .dataLSB3
        default:
            throw RigError.invalidParameter("Unknown mode: \(modeStr)")
        }
    }

    func formatMode(_ mode: Mode) -> String {
        switch mode {
        case .lsb: return "LSB"
        case .usb: return "USB"
        case .cw: return "CW"
        case .cwR: return "CWR"
        case .am: return "AM"
        case .amN: return "AMN"
        case .fm: return "FM"
        case .fmN: return "FMN"
        case .wfm: return "WFM"
        case .rtty: return "RTTY"
        case .rttyR: return "RTTYR"
        case .dataLSB: return "PKTLSB"
        case .dataUSB: return "PKTUSB"
        case .dataFM: return "PKTFM"
        case .dataFMN: return "PKTFMN"
        case .dataAM: return "PKTAM"
        case .c4fm: return "C4FM"
        case .dstar: return "D-STAR"
        case .psk: return "PSK"
        case .pskR: return "PSKR"
        case .amSync: return "AMS"
        case .p25: return "P25"
        case .dpmr: return "DPMR"
        case .nxdnVN: return "NXDN-VN"
        case .nxdnN: return "NXDN-N"
        case .dcr: return "DCR"
        case .dataUSB2: return "USBD2"
        case .dataUSB3: return "USBD3"
        case .dataLSB2: return "LSBD2"
        case .dataLSB3: return "LSBD3"
        }
    }

    /// The passband `m` reports: the radio's actual filter width where the
    /// backend can read it (Icom `0x1A 0x03`, as Hamlib `icom_get_mode`
    /// does for the current VFO, `icom.c:2804-2823`), else the nominal
    /// width for the mode.
    func passband(for mode: Mode, vfo: VFO) async -> Int {
        // The radio reports the width of the selected receiver only;
        // Hamlib uses its cache for any other VFO (`icom.c:2812-2821`).
        if vfo.isSameReceiver(as: await rigController.lastSelectedVFO()),
           let icom = await rigController.rawProtocol as? IcomCIVProtocol,
           let width = try? await icom.getPassband(for: mode) {
            return width
        }
        return defaultPassband(for: mode)
    }

    func defaultPassband(for mode: Mode) -> Int {
        // Return typical passband widths for each mode
        switch mode {
        case .lsb, .usb: return 2400
        case .cw, .cwR: return 500
        case .am: return 6000
        case .amN: return 3000
        case .fm: return 15000
        case .fmN: return 10000
        case .wfm: return 150000
        case .rtty, .rttyR: return 500
        case .dataLSB, .dataUSB: return 2400
        case .dataFM: return 15000
        case .dataFMN: return 10000
        case .dataAM: return 6000
        case .c4fm: return 12500
        case .dstar: return 6000
        case .psk, .pskR: return 500
        case .amSync: return 6000
        case .p25, .dpmr, .nxdnN, .dcr: return 12500
        case .nxdnVN: return 6250
        case .dataUSB2, .dataUSB3, .dataLSB2, .dataLSB3: return 2400
        }
    }

    // MARK: - VFO Conversion

    /// Hamlib's `MainA` ... `SubB` VFO names (`misc.c` `vfo_str`), as a band
    /// and that band's VFO A / B.
    static let bandVFOTokens: [String: (Band, VFO)] = [
        "MainA": (.main, .a), "MainB": (.main, .b), "SubA": (.sub, .a), "SubB": (.sub, .b),
    ]

    /// `V MainA` / `MainB` / `SubA` / `SubB`: the band select then the A / B
    /// select on the IC-9100 / IC-910H, measured with rigctl at `ba5c3640c`
    /// against `simic9100` / `simic910`: `V SubA` sends `07 D1`, `07 00`;
    /// `V MainB` `07 D0`, `07 01`; `V SubB` `07 D1`, `07 01`
    /// (`ic9700_set_vfo`, `ic9700.c:594-645`). Other radios keep `RPRT -1`:
    /// what Hamlib answers there depends on the backend (the Icom backend
    /// sends the same two selects to any model, `icom.c:3267-3310`, which a
    /// radio without Main / Sub refuses; the dummy accepts the names).
    private func selectBandVFO(band: Band, vfo: VFO, token: String) async throws {
        guard let icom = await rigController.rawProtocol as? IcomCIVProtocol,
              IcomCIVProtocol.bandSeparateFromVFOModels.contains(icom.radioModel) else {
            throw RigError.invalidParameter("Unknown VFO: \(token)")
        }
        try await rigController.selectIcomBandVFO(icom, band: band, vfo: vfo)
    }

    func parseVFO(_ vfoStr: String) throws -> VFO {
        let normalized = vfoStr.uppercased()

        switch normalized {
        case "VFOA", "A": return .a
        case "VFOB", "B": return .b
        case "MAIN": return .main
        case "SUB": return .sub
        default:
            throw RigError.invalidParameter("Unknown VFO: \(vfoStr)")
        }
    }

    // MARK: - Error Mapping

    private func mapRigError(_ error: RigError, command: RigctldCommand) -> RigctldResponse {
        let code: RigctldProtocol.ReturnCode

        // Mapping targets are canonical Hamlib codes.  See
        // `RigctldProtocol.ReturnCode` for the Hamlib symbols each
        // case corresponds to.
        switch error {
        case .notConnected:
            code = .ioError                  // RIG_EIO
        case .timeout:
            code = .timeout                  // RIG_ETIMEOUT
        case .invalidParameter:
            code = .invalidParam             // RIG_EINVAL
        case .commandFailed:
            code = .rejected                 // RIG_ERJCTED
        case .unsupportedOperation:
            code = .notSupported             // RIG_ENAVAIL
        case .invalidResponse:
            code = .protocolError            // RIG_EPROTO
        case .frequencyOutOfRange, .transmitNotAllowed, .modeNotSupported:
            code = .invalidParam             // RIG_EINVAL
        case .unsupportedRadio:
            code = .notSupported             // RIG_ENAVAIL
        case .serialPortError:
            code = .ioError                  // RIG_EIO
        case .busy:
            code = .rejected                 // RIG_ERJCTED
        }

        return .error(code, command: command)
    }

}
