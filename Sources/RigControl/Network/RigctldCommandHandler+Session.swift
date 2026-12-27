import Foundation

// rigctld information and combined-split commands added in completion-plan
// Milestone 2, with Hamlib 49d0aeb's reply shapes (Scripts/hamlib-bridge-diff.py).

extension RigctldCommandHandler {

    func executeSessionCommand(_ command: RigctldCommand) async throws -> RigctldResponse {
        switch command {
        case .getInfo:
            // rig_get_info returns a backend description string.
            return RigctldResponse(value: await rigController.radioName, command: command)

        case .getVFOInfo(let token):
            // Hamlib prints Freq, Mode, Width, Split and SatMode
            // (rigctl_parse.c:3357-3366).
            let vfo = try parseVFO(token)
            let hz = try await rigController.frequency(vfo: vfo, cached: false)
            let mode = try await rigController.mode(vfo: vfo, cached: false)
            let split = await rigController.capabilities.hasSplit
                ? ((try? await rigController.isSplitEnabled()) ?? false) : false
            return RigctldResponse(data: [String(hz), formatMode(mode), String(try await passband(for: mode, vfo: vfo)),
                                          split ? "1" : "0", "0"], command: command)

        case .getVFOList:
            let caps = await rigController.capabilities
            let names = caps.hasDualReceiver ? ["Main", "Sub"] : (caps.hasVFOB ? ["VFOA", "VFOB"] : ["VFOA"])
            // rig_sprintf_vfo (sprintflst.c:73) writes "%s " for each name,
            // so the list ends with a space. Hamlib 11a3d065b ends the record
            // with the separator alone (`"%s%c"`, rigctl_parse.c:3490@c615128f2),
            // dropping the extra `\n` 67fb464 had added; the framer adds nothing more.
            return RigctldResponse(value: names.map { $0 + " " }.joined(), command: command)

        case .setSplitFreqMode(let hz, let modeText, _):
            // rig_set_split_freq_mode (rig.c:5700-5735): K3/K3S/K4 prepare VFO B
            // in one verified transaction when not transmitting.
            let mode = try parseMode(modeText)
            let transmitting = (try? await rigController.isPTTEnabled()) ?? false
            if let elecraft = await rigController.rawProtocol as? ElecraftProtocol,
               [.k3, .k3S, .k4].contains(elecraft.model), !transmitting {
                try await elecraft.setSplitFrequencyMode(hz, mode: mode)
                return .ok(command: command)
            }
            let frequency = try await executeCommand(.setSplitFrequency(hz: hz))
            guard frequency.returnCode == .ok else { return .error(frequency.returnCode, command: command) }
            let modeResult = try await executeCommand(.setSplitMode(mode: modeText, passband: nil))
            return modeResult.returnCode == .ok ? .ok(command: command) : .error(modeResult.returnCode, command: command)

        case .getSplitFreqMode:
            let frequency = try await executeCommand(.getSplitFrequency)
            guard frequency.returnCode == .ok else { return .error(frequency.returnCode, command: command) }
            let mode = try await executeCommand(.getSplitMode)
            guard mode.returnCode == .ok else { return .error(mode.returnCode, command: command) }
            return RigctldResponse(data: frequency.data + mode.data, command: command)

        case .transceive:
            return .error(.deprecated, command: command)

        case .clientVersion:
            return .ok(command: command)

        default:
            return .error(.notSupported, command: command)
        }
    }
}
