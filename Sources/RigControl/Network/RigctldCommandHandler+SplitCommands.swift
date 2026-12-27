import Foundation

// Split commands (`S` / `s` / `I` / `i` / `X` / `x`), moved out of
// RigctldCommandHandler.swift to keep it under the 500-line cap.
// No behaviour change.

extension RigctldCommandHandler {

    /// `S`, `s`, `I`, `i`, `X` and `x`.
    func executeSplitCommand(_ command: RigctldCommand) async throws -> RigctldResponse {
        switch command {
        case .setSplitVFO(let enabled, let requestedTX):
            // Hamlib ignores the TX argument when disabling split (RX and TX
            // are joined). A or Main as the TX VFO is Icom-only here
            // (RigctldCommandHandler+SplitVFOName); other backends refuse it.
            let target = try requestedTX.map { try parseVFO($0) }
            let icom = await rigController.rawProtocol as? IcomCIVProtocol
            let reverse = enabled && target != nil && target != .b && target != .sub
            if reverse && icom == nil {
                // thd72_set_split_vfo refuses any TX VFO but B with
                // -RIG_EINVAL (thd72.c:268-271), before any I/O (targetable
                // frequency, so no set_vfo first: thd72.c:1701, rig.c:6620).
                if await rigController.rawProtocol is THD72Protocol {
                    return .error(.invalidParam, command: command)
                }
                throw RigError.unsupportedOperation("Requested split TX VFO is not implemented")
            }
            guard await rigController.capabilities.hasSplit else {
                return .error(.notSupported, command: command)
            }
            // A repeat of the cached state sends nothing (RigctldCommandHandler+SplitRouting).
            if let target, await repeatsCachedSplit(enabled: enabled, transmit: target) {
                return .ok(command: command)
            }
            // Satellite mode on and off from the TX VFO (RigctldCommandHandler+SatelliteSplit).
            if let icom, Self.icomSatelliteModeSplitModels.contains(icom.radioModel),
               try await applySatelliteModeForSplit(icom, enabled: enabled, transmit: target) {
                return .ok(command: command)
            }
            if reverse, let icom, let target {
                try await prepareIcomSplit(icom, transmit: target)
            }
            try await rigController.setSplit(enabled)
            return .ok(command: command)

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

        case .setSplitFrequency(let hz):
            let caps = await rigController.capabilities
            if caps.hasSplit {
                // Fails in satellite mode (RigctldCommandHandler+SatelliteSplitWrites).
                if let refusal = await satelliteModeSplitWriteRefusal(for: command) { return refusal }
                let wasOn = cachedSplit == true
                try await rigController.setRigctldSplitFrequency(hz)
                // Split on publishes the other VFO as TX (RigctldCommandHandler+SplitRouting).
                if !wasOn {
                    let other = await publishedSplitVFOName(await otherSplitVFO())
                    publishSplitRouting(enabled: true, transmit: await hamlibOtherVFOName() ?? other)
                    await noteHamlibCurrentVFOAfterSplitFrequency()
                }
                return .ok(command: command)
            } else {
                return .error(.notSupported, command: command)
            }

        case .getSplitFrequency:
            let caps = await rigController.capabilities
            if caps.hasSplit {
                // IC-9700 satellite mode (RigctldCommandHandler+SatelliteSplitReads).
                if let read = try await satelliteModeSplitRead(for: command) { return read }
                let freq = try await rigController.frequency(vfo: try await rigController.rigctldTransmitVFO(), cached: false)
                return .frequency(freq, command: command)
            } else {
                return .error(.notSupported, command: command)
            }

        case .setSplitMode(let modeStr, let passband):
            let caps = await rigController.capabilities
            if caps.hasSplit {
                let ft991 = (await rigController.rawProtocol as? YaesuCATProtocol)?.usesFT991SplitMode == true
                guard await supportsDirectSplitMode() || ft991 else {
                    return .error(.notSupported, command: command)
                }
                if let refusal = await satelliteModeSplitWriteRefusal(for: command) { return refusal }
                let mode = try parseMode(modeStr)
                // Split on first, except the K3 / K3S (after) and the K4
                // (never): RigctldCommandHandler+SplitRouting.
                let elecraft = (await rigController.rawProtocol as? ElecraftProtocol)?.model
                let k3 = elecraft == .k3 || elecraft == .k3S
                if !k3, elecraft != .k4, cachedSplit != true,
                   let failure = try await turnSplitOnForSplitMode() {
                    return failure
                }
                // Hamlib's assisted path, split off around the mode write, on
                // the FT-991 / FT-991A and FR/FT Kenwoods
                // (YaesuCATProtocol+FT991SplitMode, KenwoodProtocol+AssistedSplitMode).
                if let yaesu = await rigController.rawProtocol as? YaesuCATProtocol {
                    if ft991 { try await yaesu.setFT991SplitModeAssisted(mode) } else { try await yaesu.setSplitMode(mode) }
                } else if let kenwood = await rigController.rawProtocol as? KenwoodProtocol {
                    if kenwood.usesAssistedSplitMode {
                        try await kenwood.setSplitModeAssisted(mode)
                    } else {
                        try await kenwood.setSplitMode(mode)
                    }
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
                if k3 { try await turnK3SplitOnAfterSplitMode() }
                return .ok(command: command)
            } else {
                return .error(.notSupported, command: command)
            }

        case .getSplitMode:
            let caps = await rigController.capabilities
            if caps.hasSplit {
                if let read = try await satelliteModeSplitRead(for: command) { return read }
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

        default:
            throw RigError.unsupportedOperation("Not a split command: \(command)")
        }
    }

    // A current-VFO mode command cannot safely serve rigctld's VFO-B
    // split mode request until receive-VFO switching and restoration exist.
    func supportsDirectSplitMode() async -> Bool {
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
}
