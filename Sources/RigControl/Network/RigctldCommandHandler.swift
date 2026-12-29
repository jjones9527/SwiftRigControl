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

    /// Daemon-wide split state as Hamlib caches it: set by `S`, `s`, `I` and
    /// `X`, `nil` until one of them runs (RigctldCommandHandler+SplitCache).
    var cachedSplit: Bool?

    /// The split state and TX VFO Hamlib would have cached for `s`, with the
    /// time it was published (RigctldCommandHandler+SplitRouting).
    var splitRouting: SplitRoutingEntry?

    /// How long `s` answers from ``splitRouting`` without reading the radio:
    /// Hamlib's default `cache_timeout`, 1000 ms (`cache.c:92`).
    var splitRoutingWindow: Duration = .milliseconds(1000)

    /// Hamlib's cached current VFO, where it is `currVFO` or named apart
    /// from our selection (RigctldCommandHandler+HamlibCurrentVFO).
    var hamlibCurrentVFO: HamlibCurrentVFO = .atOpen

    /// The Sub band width Hamlib cached at the last satellite-mode `x` on the
    /// IC-9700 (RigctldCommandHandler+SatelliteSplitReads); 0 before one.
    var satelliteSubCachedWidth = 0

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

    // MARK: - Command Execution

    func executeCommand(_ command: RigctldCommand) async throws -> RigctldResponse {
        if let early = await splitOffResponse(for: command) { return early }
        if let cached = await cachedSplitVFOResponse(for: command) { return cached }
        let response = try await dispatchCommand(command)
        await noteSplitState(after: command, response: response)
        await noteHamlibCurrentVFO(after: command, response: response)
        return response
    }

    private func dispatchCommand(_ command: RigctldCommand) async throws -> RigctldResponse {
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
            let passband = try await passband(for: mode, vfo: vfo)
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
            // Hamlib rig_get_vfo: backend readback, else the last set_vfo;
            // -RIG_ENAVAIL without get_vfo (RigctldCommandHandler+SatelliteSplitWrites).
            // Deliberate divergence: the IC-9700 has no .get_vfo either
            // (`ic9700.c:492-493` at ba5c3640c), so rigctld answers RPRT -11,
            // but we answer the current VFO (owner decision 2026-12-28).
            if let icom = await rigController.rawProtocol as? IcomCIVProtocol,
               Self.noGetVFOModels.contains(icom.radioModel) {
                return .error(.notSupported, command: command)
            }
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

        // Split operation (RigctldCommandHandler+SplitCommands)
        case .setSplitVFO, .getSplitVFO, .setSplitFrequency, .getSplitFrequency,
             .setSplitMode, .getSplitMode:
            return try await executeSplitCommand(command)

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
