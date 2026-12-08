import Foundation

// rigctld `G` (vfo_op), `U` / `u` (set/get func) and `g` (scan) dispatch.
// Split from RigctldCommandHandler.swift to keep it under the 500-line
// soft cap; methods are internal because executeCommand calls them.

extension RigctldCommandHandler {

    // MARK: - VFO operations (v1.1)

    func runVFOOp(op: String, command: RigctldCommand) async throws -> RigctldResponse {
        // Hamlib token → SwiftRigControl `VFOOperation`.
        // Bit names lifted from `rig_strvfo_op` (src/misc.c).
        let token = op.uppercased()
        let mapped: VFOOperation
        switch token {
        case "CPY":         mapped = .copyVFO
        case "XCHG":        mapped = .exchange
        case "TOGGLE":      mapped = .toggle
        case "FROM_VFO":    mapped = .vfoToMemory
        case "TO_VFO":      mapped = .memoryToVFO
        case "MCL":         mapped = .memoryClear
        case "UP":          mapped = .stepUp
        case "DOWN":        mapped = .stepDown
        case "BAND_UP":     mapped = .bandUp
        case "BAND_DOWN":   mapped = .bandDown
        case "TUNE":        mapped = .tune
        default:
            return .error(.invalidParam, command: command)
        }
        // K3/K3S step VFO B directly (UPB/DNB, Hamlib 7d35955).
        if let target = Self.requestedVFO, !target.isSameReceiver(as: await rigController.lastSelectedVFO()),
           let elecraft = await rigController.rawProtocol as? ElecraftProtocol {
            try await elecraft.performVFOOperation(mapped, vfo: target)
            return .ok(command: command)
        }
        try await requireCurrentVFOTarget()
        try await rigController.performVFOOperation(mapped)
        return .ok(command: command)
    }

    // MARK: - Function toggles (Phase 4.5)

    func setFunc(name: String, enabled: Bool, command: RigctldCommand) async throws -> RigctldResponse {
        let normalized = name.uppercased()
        switch normalized {
        case "FAGC":
            guard ["Kenwood TS-570D", "Kenwood TS-570S"].contains(await rigController.radioName),
                  let radio = await rigController.rawProtocol as? KenwoodProtocol else { throw RigError.unsupportedOperation("FAGC is not supported") }
            try await radio.setTS570FastAGC(enabled)
            return .ok(command: command)
        case "DSQL":
            guard let radio = await rigController.rawProtocol as? IcomCIVProtocol else { throw RigError.unsupportedOperation("DSQL is not supported") }
            try await radio.setDigitalSquelchMode(enabled ? 1 : 0)
            return .ok(command: command)
        case "SQL":
            guard let radio = await rigController.rawProtocol as? KenwoodProtocol else { throw RigError.unsupportedOperation("SQL is not supported") }
            try await radio.setPowerSDRSquelch(enabled)
            return .ok(command: command)
        case "SBKIN":
            try await rigController.setBreakIn(enabled ? .semi : .off)
            return .ok(command: command)

        case "FBKIN":
            if enabled {
                try await rigController.setBreakIn(.full)
            } else {
                // "Full break-in off". Kenwood can't switch break-in off
                // over CAT, and Hamlib sends the semi-break-in delay
                // (SD0050) there, so fall back to .semi.
                do {
                    try await rigController.setBreakIn(.off)
                } catch RigError.unsupportedOperation {
                    try await rigController.setBreakIn(.semi)
                }
            }
            return .ok(command: command)

        // Hamlib RIG_FUNC_NB / RIG_FUNC_NR are on/off switches; the levels
        // are separate (L NB / L NR). Through v1.3.1 these returned
        // RPRT -4. Our NR API couples state and level, so turning NR on
        // from off uses mid-scale; if it is already on nothing is sent.
        case "NB":
            if await rigController.radioName == "Ten-Tec Jupiter (TT-538)",
               let radio = await rigController.rawProtocol as? TenTecLegacyProtocol {
                try await radio.setJupiterNoiseFunction(0, enabled: enabled)
                return .ok(command: command)
            }
            if let radio = await rigController.rawProtocol as? TenTecOrionProtocol,
               radio.radioModel != .eagle,
               await rigController.writableHamlibLevels.contains(.noiseReduction) {
                try await radio.setHamlibNoiseBlanker(enabled)
                return .ok(command: command)
            }
            try await rigController.setNoiseBlanker(enabled ? .enabled(level: nil) : .off)
            return .ok(command: command)

        case "NR":
            if await rigController.radioName == "Ten-Tec Eagle" {
                let current = try await rigController.level(.noiseReduction)
                if !enabled || current == 0 { try await rigController.setLevel(.noiseReduction, value: enabled ? 0.5 : 0) }
                return .ok(command: command)
            }
            if await rigController.radioName == "Ten-Tec Jupiter (TT-538)",
               let radio = await rigController.rawProtocol as? TenTecLegacyProtocol {
                try await radio.setJupiterNoiseFunction(1, enabled: enabled)
                return .ok(command: command)
            }
            if let radio = await rigController.rawProtocol as? TenTecLegacyProtocol, radio.supportsLocalTuningStep {
                try await radio.setPegasusNoiseReduction(enabled)
                return .ok(command: command)
            }
            // Hamlib RIG_FUNC_NR only switches NR; the stored level stays
            // (owner decision 2026-12-07). Radios without a separate switch
            // (the Dummy) still get a mid level when switched on from off.
            if try await rigController.switchNoiseReduction(enabled) {
                return .ok(command: command)
            }
            if !enabled {
                try await rigController.setNoiseReduction(.off)
            } else if case .off = try await rigController.noiseReduction() {
                try await rigController.setNoiseReduction(.enabled(level: 128))
            }
            return .ok(command: command)

        // Hamlib RIG_FUNC_RIT / RIG_FUNC_XIT switch the clarifier on or off
        // and keep its offset (icom.c `S_FUNC_RIT`, newcat `RT` / `XT`).
        // Through v1.3.1 these returned RPRT -4.
        case "RIT" where await switchOnlyClarifier() != nil:
            try await switchOnlyClarifier()?.setClarifierSwitch(xit: false, enabled: enabled)
            return .ok(command: command)

        case "XIT" where await switchOnlyClarifier() != nil:
            try await switchOnlyClarifier()?.setClarifierSwitch(xit: true, enabled: enabled)
            return .ok(command: command)

        case "RIT":
            let offset = try await currentOffset { try await self.rigController.getRIT(cached: false) }
            try await rigController.setRIT(RITXITState(enabled: enabled, offset: offset))
            return .ok(command: command)

        case "XIT":
            let offset = try await currentOffset { try await self.rigController.getXIT(cached: false) }
            try await rigController.setXIT(RITXITState(enabled: enabled, offset: offset))
            return .ok(command: command)

        default:
            // v1.1: also map the RigFunction enum — Hamlib bit
            // names match our enum's raw values once normalised.
            if let function = mapHamlibFuncBit(normalized) {
                try await rigController.setFunction(function, enabled: enabled)
                return .ok(command: command)
            }
            return .error(.notImplemented, command: command)
        }
    }

    /// The clarifier's current offset, or 0 on radios that can't read it
    /// back (the G90's RIT is set-only, Hamlib `aff6e940`).
    /// The Kenwood protocol of a radio with RT/XT switches but no offset
    /// commands (PowerSDR, Thetis), else `nil`.
    func switchOnlyClarifier() async -> (any ClarifierSwitching)? {
        let raw = await rigController.rawProtocol
        // FT-817 family: RIG_FUNC_RIT is `05`/`85` alone (ft817.c:1767).
        if let portable = raw as? YaesuPortableCAT { return portable }
        guard let kenwood = raw as? KenwoodProtocol,
              case .switchOnly = kenwood.clarifierStyle else { return nil }
        return kenwood
    }

    func currentOffset(_ read: () async throws -> RITXITState) async throws -> Int {
        do {
            return try await read().offset
        } catch RigError.unsupportedOperation {
            return 0
        }
    }

    func getFunc(name: String, command: RigctldCommand) async throws -> RigctldResponse {
        let normalized = name.uppercased()
        switch normalized {
        case "FAGC":
            guard ["Kenwood TS-570D", "Kenwood TS-570S"].contains(await rigController.radioName),
                  let radio = await rigController.rawProtocol as? KenwoodProtocol else { throw RigError.unsupportedOperation("FAGC is not supported") }
            return RigctldResponse(value: try await radio.ts570FastAGC() ? "1" : "0", command: command)
        case "OVF_STATUS":
            guard let radio = await rigController.rawProtocol as? IcomCIVProtocol else { throw RigError.unsupportedOperation("Overflow status is not supported") }
            return RigctldResponse(value: try await radio.overflowStatus() ? "1" : "0", command: command)
        case "DSQL":
            guard let radio = await rigController.rawProtocol as? IcomCIVProtocol else { throw RigError.unsupportedOperation("DSQL is not supported") }
            return RigctldResponse(value: String(try await radio.digitalSquelchMode()), command: command)
        case "SQL":
            guard let radio = await rigController.rawProtocol as? KenwoodProtocol else { throw RigError.unsupportedOperation("SQL is not supported") }
            return RigctldResponse(value: try await radio.powerSDRSquelch() ? "1" : "0", command: command)
        case "SBKIN":
            let mode = try await rigController.breakIn()
            return RigctldResponse(value: mode == .semi ? "1" : "0", command: command)

        case "FBKIN":
            let mode = try await rigController.breakIn()
            return RigctldResponse(value: mode == .full ? "1" : "0", command: command)

        case "NB":
            if await rigController.radioName == "Ten-Tec Jupiter (TT-538)",
               let radio = await rigController.rawProtocol as? TenTecLegacyProtocol {
                return RigctldResponse(value: try await radio.jupiterNoiseFunction(0) ? "1" : "0", command: command)
            }
            if let radio = await rigController.rawProtocol as? TenTecOrionProtocol,
               radio.radioModel != .eagle,
               await rigController.readableHamlibLevels.contains(.noiseReduction) {
                let on = try await rigController.level(.noiseReduction) != 0
                return RigctldResponse(value: on ? "1" : "0", command: command)
            }
            if let radio = await rigController.rawProtocol as? YaesuCATProtocol,
               await rigController.capabilities.supportedFunctions.contains(.noiseBlanker2) {
                let on = try await radio.hamlibNoiseBlankerModeOne()
                return RigctldResponse(value: on ? "1" : "0", command: command)
            }
            let on = try await rigController.noiseBlanker() != .off
            return RigctldResponse(value: on ? "1" : "0", command: command)

        case "NR":
            if await rigController.radioName == "Ten-Tec Eagle" {
                return RigctldResponse(value: try await rigController.level(.noiseReduction) == 0 ? "0" : "1", command: command)
            }
            if await rigController.radioName == "Ten-Tec Jupiter (TT-538)",
               let radio = await rigController.rawProtocol as? TenTecLegacyProtocol {
                return RigctldResponse(value: try await radio.jupiterNoiseFunction(1) ? "1" : "0", command: command)
            }
            if let radio = await rigController.rawProtocol as? TenTecLegacyProtocol, radio.supportsLocalTuningStep {
                return RigctldResponse(value: try await radio.pegasusNoiseReduction() ? "1" : "0", command: command)
            }
            let on = try await rigController.noiseReduction() != .off
            return RigctldResponse(value: on ? "1" : "0", command: command)

        case "RIT" where await switchOnlyClarifier() != nil:
            let on = try await switchOnlyClarifier()?.clarifierSwitch(xit: false) ?? false
            return RigctldResponse(value: on ? "1" : "0", command: command)

        case "XIT" where await switchOnlyClarifier() != nil:
            let on = try await switchOnlyClarifier()?.clarifierSwitch(xit: true) ?? false
            return RigctldResponse(value: on ? "1" : "0", command: command)

        case "RIT":
            let on = try await rigController.getRIT(cached: false).enabled
            return RigctldResponse(value: on ? "1" : "0", command: command)

        case "XIT":
            let on = try await rigController.getXIT(cached: false).enabled
            return RigctldResponse(value: on ? "1" : "0", command: command)

        default:
            if let function = mapHamlibFuncBit(normalized) {
                let on = try await rigController.getFunction(function)
                return RigctldResponse(value: on ? "1" : "0", command: command)
            }
            return .error(.notImplemented, command: command)
        }
    }

    /// Maps a Hamlib `RIG_FUNC_*` token (e.g. "COMP", "VOX",
    /// "LOCK") to our ``RigFunction`` enum. Returns `nil` for
    /// tokens we don't cover (which falls through to
    /// `.notImplemented` for backward compat with the original
    /// Phase 4.5 surface).
    func mapHamlibFuncBit(_ token: String) -> RigFunction? {
        switch token {
        case "COMP":        return .compressor
        case "VOX":         return .vox
        case "TONE":        return .ctcssTone
        case "TSQL":        return .ctcssSquelch
        case "CSQL":        return .dcsSquelch
        case "ARO":         return .automaticRepeaterOffset
        case "AIP":         return .advancedInterceptionPoint
        case "LOCK":        return .lock
        case "TUNER":       return .tuner
        case "ANF":         return .autoNotch
        case "MN":          return .manualNotch
        case "SATMODE":     return .satelliteMode
        case "MON":         return .monitor
        case "AFC":         return .autoFrequencyControl
        case "BC":          return .beatCancel
        case "BC2":         return .beatCancel2
        case "NB2":         return .noiseBlanker2
        case "APF":         return .audioPeakFilter
        case "REV":         return .reverseSplit
        case "DUAL_WATCH":  return .dualWatch
        case "DIVERSITY":   return .diversity
        case "MUTE":        return .mute
        case "RF":          return .rttyFilter
        case "SCOPE":       return .scope
        case "SYNC":        return .vfoSync
        case "TRANSCEIVE":  return .civTransceive
        case "RESUME":      return .scanResume
        case "VSC":         return .voiceSquelch
        default:            return nil
        }
    }

    // MARK: - Scanning (Phase 4.5)

    func runScan(function: String, channel: Int, command: RigctldCommand) async throws -> RigctldResponse {
        let normalized = function.uppercased()
        if normalized == "?" {
            // rigctl_parse.c:4942 prints rig_sprintf_scan(caps->scan_ops): the
            // names in bit order, each followed by a space.
            let caps = await rigController.capabilities
            let names = [
                (caps.supportsMemoryScan, "MEM"), (caps.supportsSelectedMemoryScan, "SLCT"),
                (caps.supportsPriorityScan, "PRIO"), (caps.supportsProgrammedScan, "PROG"),
                (caps.supportsDeltaFScan, "DELTA"), (caps.supportsVFOScan, "VFO"),
            ].filter(\.0).map { $0.1 + " " }.joined()
            return RigctldResponse(value: names, command: command)
        }
        if normalized == "STOP" {
            try await rigController.stopScan()
            return .ok(command: command)
        }
        let kind: ScanKind
        switch normalized {
        case "VFO":   kind = .vfo
        case "MEM":   kind = .memory
        case "SLCT":  kind = .selectedMemory
        case "PRIO":  kind = .priority
        case "PROG":  kind = .programmed
        case "DELTA": kind = .deltaF
        default:
            return .error(.invalidParam, command: command)
        }
        // newcat_scan formats the channel into SC<ch>; (1 up, 2 down, 0 stops),
        // so a Yaesu VFO scan takes its direction from rigctl's second argument.
        if kind == .vfo, let yaesu = await rigController.rawProtocol as? YaesuCATProtocol {
            try await yaesu.startVFOScan(channel: channel)
            return .ok(command: command)
        }
        try await rigController.startScan(kind)
        return .ok(command: command)
    }
}
