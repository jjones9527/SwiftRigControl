import Foundation

// MARK: - Function toggles (v1.1 parity)
//
// Kenwood text command map, cross-checked against Hamlib
// `rigs/kenwood/kenwood.c::kenwood_set_func` / `kenwood_get_func`:
//
//   "PR"  + 0/1          compressor
//   "VX"  + 0/1          VOX ("ZZVE" on PowerSDR / Thetis)
//   "TO"  + 0/1          CTCSS tone
//   "CT"  + 0/1          CTCSS squelch
//   "LK"  + 0/1          lock; LKn0 on the TS-590, LKnn on the TS-480 /
//                        TS-2000 (KenwoodLevelProfile.lockForm)
//   "AC1" + 0/1 + "0"    tuner on/off, no tune cycle; ACnn0 on the
//                        TS-590, "AC n0" on the TS-570, ZZTUn on
//                        PowerSDR (KenwoodLevelProfile.tunerForm)
//   "NT"  + 0/1          auto notch
//   "BC"  + 0/1          beat canceller
//   "NB2" + 0/1          noise blanker 2 (TS-890S only)
//
// PowerSDR / Thetis add MUTE (`ZZMA`) and SQL (`ZZSO`, bridge only).
// Kenwood doesn't expose MN, SATMODE, MUTE, REV, MON, AFC,
// DUAL_WATCH, SCOPE, RESUME via the text protocol — those throw
// .unsupportedOperation here.

extension KenwoodProtocol {

    func setTS570FastAGC(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await sendSetCommand(enabled ? "GT002" : "GT004")
        }
    }

    /// PowerSDR / Thetis squelch switch, Hamlib RIG_FUNC_SQL: `ZZSO0`/`ZZSO1`
    /// (powersdr_set_func, flex6xxx.c:1165). Not a ``RigFunction``; the
    /// rigctld bridge routes `U SQL` here.
    func setPowerSDRSquelch(_ enabled: Bool) async throws {
        guard levelProfile.tunerForm == .powerSDR else { throw RigError.unsupportedOperation("SQL is not supported") }
        try await withCATTransaction { try await sendSetCommand(enabled ? "ZZSO1" : "ZZSO0") }
    }

    /// Reads the PowerSDR / Thetis squelch switch (`ZZSO` → `ZZSO0`/`ZZSO1`,
    /// powersdr_get_func, flex6xxx.c:1208).
    func powerSDRSquelch() async throws -> Bool {
        guard levelProfile.tunerForm == .powerSDR else { throw RigError.unsupportedOperation("SQL is not supported") }
        return try await withCATTransaction {
            try await sendCommand("ZZSO")
            let reply = try await receiveResponse()
            guard reply == "ZZSO0" || reply == "ZZSO1" else { throw RigError.invalidResponse }
            return reply == "ZZSO1"
        }
    }

    func ts570FastAGC() async throws -> Bool {
        try await withCATTransaction {
            try await sendCommand("GT")
            let reply = try await receiveResponse()
            guard reply == "GT002" || reply == "GT004" else { throw RigError.invalidResponse }
            return reply == "GT002"
        }
    }

    public func setFunction(_ function: RigFunction, enabled: Bool) async throws {
        try await withCATTransaction {
            try await setFunctionInTransaction(function, enabled: enabled)
        }
    }

    func setFunctionInTransaction(_ function: RigFunction, enabled: Bool) async throws {
        try await sendSetCommand(try kenwoodSetCommand(for: function, enabled: enabled))
    }

    public func getFunction(_ function: RigFunction) async throws -> Bool {
        try await withCATTransaction {
            try await getFunctionInTransaction(function)
        }
    }

    func getFunctionInTransaction(_ function: RigFunction) async throws -> Bool {
        let (query, replyPrefix) = try kenwoodQuery(for: function)
        try await sendCommand(query)
        let response = try await receiveResponse()
        guard response.hasPrefix(replyPrefix) else {
            throw RigError.invalidResponse
        }
        let digits = Array(response.dropFirst(replyPrefix.count))
        switch function {
        case .beatCancel, .beatCancel2:
            guard digits.count == 1, ["0", "1", "2"].contains(digits[0]) else { throw RigError.invalidResponse }
            return digits[0] == (function == .beatCancel ? "1" : "2")
        case .advancedInterceptionPoint:
            guard digits.count == 1, digits[0] == "0" || digits[0] == "1" else { throw RigError.invalidResponse }
            return digits[0] == "1"
        case .ctcssTone:
            guard digits.count == 1, digits[0] == "0" || digits[0] == "1" else { throw RigError.invalidResponse }
            return digits[0] == "1"
        case .monitor:
            guard digits.count == 3, digits[0] == "0", digits[1] == "0",
                  let level = digits[2].wholeNumberValue else { throw RigError.invalidResponse }
            return level != 0
        case .tuner where levelProfile.tunerForm != .powerSDR:
            // AC P1 P2 P3: P2 is the TX tuner (kenwood_get_func, kenwood.c:4633).
            guard digits.count >= 2 else { throw RigError.invalidResponse }
            return digits[1] == "1"
        default:
            // The first digit is the state, also for LKn0 / LKnn.
            guard let first = digits.first else { throw RigError.invalidResponse }
            return first == "1"
        }
    }

    private func kenwoodSetCommand(for function: RigFunction, enabled: Bool) throws -> String {
        let d = enabled ? "1" : "0"
        switch function {
        case .lock:
            switch levelProfile.lockForm {
            case .single:       return "LK\(d)"
            case .trailingZero: return "LK\(d)0"
            case .doubled:      return "LK\(d)\(d)"
            }
        case .tuner:
            // Through v1.3.1 this sent AC111 for "on", which starts a tune
            // cycle, and AC110 for "off", which is Hamlib's "on".
            switch levelProfile.tunerForm {
            case .standard:           return "AC1\(d)0"
            case .receiveAndTransmit: return "AC\(d)\(d)0"
            case .ts570:              return "AC \(d)0"
            case .powerSDR:           return "ZZTU\(d)"
            }
        case .vox:
            return levelProfile.voxPrefix + d
        case .monitor:
            guard capabilities.supportedFunctions.contains(function) else { throw RigError.unsupportedOperation("MON is not supported by this radio") }
            return "ML00\(d)"
        case .beatCancel2:
            guard capabilities.supportedFunctions.contains(function) else { throw RigError.unsupportedOperation("BC2 is not supported by this radio") }
            return "BC\(enabled ? "2" : "0")"
        default:
            return try kenwoodQuery(for: function).query + d
        }
    }

    /// The read command and the prefix of its reply.
    private func kenwoodQuery(for function: RigFunction) throws -> (query: String, replyPrefix: String) {
        switch function {
        case .compressor: return (levelProfile.compressorSwitch, levelProfile.compressorSwitch)
        case .vox:        return (levelProfile.voxPrefix, levelProfile.voxPrefix)
        case .ctcssTone:  return ("TO", "TO")
        case .ctcssSquelch: return ("CT", "CT")
        case .lock:       return ("LK", "LK")
        case .tuner:
            return levelProfile.tunerForm == .powerSDR ? ("ZZTU", "ZZTU") : ("AC", "AC")
        case .autoNotch:  return ("NT", "NT")
        case .beatCancel: return ("BC", "BC")
        case .beatCancel2:
            guard capabilities.supportedFunctions.contains(function) else { throw RigError.unsupportedOperation("BC2 is not supported by this radio") }
            return ("BC", "BC")
        case .noiseBlanker2: return ("NB2", "NB2")
        case .mute where levelProfile.tunerForm == .powerSDR:
            // PowerSDR / Thetis RIG_FUNC_MUTE (flex6xxx.c:1157, 1196).
            return ("ZZMA", "ZZMA")
        case .monitor:
            guard capabilities.supportedFunctions.contains(function) else { throw RigError.unsupportedOperation("MON is not supported by this radio") }
            return ("ML", "ML")
        case .advancedInterceptionPoint:
            guard capabilities.supportedFunctions.contains(function) else { throw RigError.unsupportedOperation("AIP is not supported by this radio") }
            return ("MX", "MX")
        case .automaticRepeaterOffset, .dcsSquelch, .manualNotch, .satelliteMode, .rttyFilter,
             .autoFrequencyControl, .dualWatch, .audioPeakFilter,
             .voiceSquelch, .reverseSplit, .mute, .diversity,
             .scope, .scanResume, .vfoSync, .civTransceive:
            throw RigError.unsupportedOperation(
                "Function '\(function.rawValue)' has no Kenwood text-protocol equivalent"
            )
        }
    }
}
