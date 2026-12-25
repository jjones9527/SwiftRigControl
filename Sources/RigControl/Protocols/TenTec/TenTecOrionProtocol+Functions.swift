import Foundation

// MARK: - Function toggles (Hamlib tt565_set_func / tt565_get_func)
//
// Hamlib 49d0aeb orion.c:2083 and 2144: LOCK is `*AL` / `*AU` for the
// current VFO, read back with `?AU` → `@AL` or `@AU`. which_vfo resolves
// the current VFO from Hamlib's cached selection, which starts on A; the
// Orion has no VFO select command, so this always addresses VFO A.
// Ten-Tec 565 programmer guide rev 1.2 p.28 specifies ASCII digits for
// TUNER/VOX, correcting Hamlib's binary %c formatting.

extension TenTecOrionProtocol: SupportsFunctions {

    /// Sets the VFO A lock.
    /// - Parameters:
    ///   - function: `.lock`.
    ///   - enabled: Whether to lock.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   transport error.
    public func setFunction(_ function: RigFunction, enabled: Bool) async throws {
        let command: String
        switch function {
        case .lock: command = enabled ? "AL" : "AU"
        case .autoNotch where radioModel == .eagle:
            command = enabled ? "RMNA1" : "RMNA0"
        case .vox, .tuner:
            guard capabilities.supportedFunctions.contains(function) else { throw RigError.unsupportedOperation("Function is not supported") }
            command = (function == .vox ? "TV" : "TT") + (enabled ? "1" : "0")
        default: throw RigError.unsupportedOperation("\(function.rawValue) is not mapped for the Orion")
        }
        try await withCATTransaction { try await sendSet(Array(command.utf8)) }
    }

    /// Reads the VFO A lock.
    /// - Parameter function: `.lock`.
    /// - Returns: Whether VFO A is locked.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   malformed-response or transport error.
    public func getFunction(_ function: RigFunction) async throws -> Bool {
        guard function == .lock || ((function == .vox || function == .tuner || function == .autoNotch) && capabilities.supportedFunctions.contains(function)) else {
            throw RigError.unsupportedOperation("\(function.rawValue) is not mapped for the Orion")
        }
        return try await withCATTransaction {
            let query = function == .lock ? "AU" : function == .vox ? "TV" : function == .autoNotch ? "RMNA" : "TT"
            try await sendQuery(Array(query.utf8))
            let reply = try await readResponse()
            guard let text = String(bytes: reply, encoding: .ascii) else { throw RigError.invalidResponse }
            if function == .lock {
                guard text == "AL" || text == "AU" else { throw RigError.invalidResponse }
                return text == "AL"
            }
            guard text == query + "0" || text == query + "1" else { throw RigError.invalidResponse }
            return text == query + "1"
        }
    }
}


// Hamlib 49d0aeb orion.c: main-receiver IF and anti-VOX.
extension TenTecOrionProtocol: SupportsHamlibLevels {
    public func readableHamlibLevels(model: String) -> Set<HamlibLevel> {
        // `l RF` reads `?RMG` through the shared tt565_get_level (orion.c:1632);
        // tt599 caps declare RF readable but not settable (orion.h:456-457 at
        // ba5c3640c), so rigctl refuses the set (has_set_level).
        if model == "Ten-Tec Eagle", radioModel == .eagle { return [.preamp, .attenuator, .noiseReduction, .rfPower, .agc, .rfGain] }
        return ["Ten-Tec Orion (TT-565)", "Ten-Tec Orion II (TT-566)"].contains(model) ? [.ifShift, .antiVOX, .voxDelay, .voxGain, .audioGain, .squelch, .attenuator, .rfPower, .cwPitch, .agc, .rfGain, .micGain, .compressor, .keySpeed, .noiseReduction, .preamp] : []
    }

    public func writableHamlibLevels(model: String) -> Set<HamlibLevel> {
        var levels = readableHamlibLevels(model: model)
        if radioModel == .eagle { levels.remove(.rfGain) }
        return levels
    }

    public func setHamlibLevel(_ level: HamlibLevel, value: Double, model: String) async throws {
        guard writableHamlibLevels(model: model).contains(level) else { throw RigError.unsupportedOperation("Unsupported Orion level") }
        guard value.isFinite else { throw RigError.invalidParameter("Invalid level") }
        let command: String
        switch level {
        case .ifShift:
            guard (-1_000_000...1_000_000).contains(value) else { throw RigError.invalidParameter("Invalid IF shift") }
            command = "RMP\(Int(value.rounded()))"
        case .voxDelay:
            guard (0...100).contains(value) else { throw RigError.invalidParameter("VOXDELAY must be 0...100 tenths") }
            command = String(format: "TH%.2f", locale: Locale(identifier: "en_US_POSIX"), value.rounded() / 10)
        case .antiVOX:
            guard (0...1).contains(value) else { throw RigError.invalidParameter("ANTIVOX must be 0...1") }
            command = "TA\(Int(value * 100))"
        case .attenuator:
            guard value >= 0, value <= Double(Int32.max), value.rounded() == value else { throw RigError.invalidParameter("Invalid attenuator setting") }
            let stage = radioModel == .eagle ? (value >= 12 ? 1 : 0) : [6, 12, 18].filter { Double($0) <= value }.count
            command = "RMT\(stage)"
        case .preamp:
            guard value == 0 || value == (radioModel == .eagle ? 10 : 20) else { throw RigError.invalidParameter("Unsupported PREAMP setting") }
            command = value == 0 ? "RME0" : "RME1"
        case .cwPitch:
            guard value.rounded() == value else { throw RigError.invalidParameter("CWPITCH must be an integer") }
            command = "CT\(Int(min(max(value, 300), 1200)))"
        case .keySpeed:
            guard value.rounded() == value else { throw RigError.invalidParameter("KEYSPD must be an integer") }
            command = "CS\(Int(min(max(value, 10), 60)))"
        case .rfPower:
            guard (0...1).contains(value) else { throw RigError.invalidParameter("RFPOWER must be 0...1") }
            command = "TP\(Int(value * 100))"
        case .agc:
            let codes: [Double: String] = radioModel == .eagle ? [2: "F", 3: "S", 5: "M"] : [0: "O", 2: "F", 3: "S", 4: "P", 5: "M"]
            guard let code = codes[value] else { throw RigError.invalidParameter("Unsupported Orion AGC mode") }
            command = "RMA" + code
        case .rfGain, .micGain, .compressor:
            guard (0...1).contains(value) else { throw RigError.invalidParameter("Level must be 0...1") }
            let prefix = level == .rfGain ? "RMG" : level == .micGain ? "TM" : "TS"
            let scale = level == .compressor ? 9.0 : 100.0
            command = prefix + String(Int(value * scale))
        case .noiseReduction:
            guard (0...1).contains(value) else { throw RigError.invalidParameter("NR must be 0...1") }
            command = radioModel == .eagle ? "RMNN\(min(9, Int(value * 10)))" : "RMNB\(Int(value * 9))"
        case .voxGain, .audioGain, .squelch:
            guard (0...1).contains(value) else { throw RigError.invalidParameter("Level must be 0...1") }
            switch level {
            case .voxGain: command = "TG\(Int(value * 100))"
            case .audioGain: command = "UM\(Int(value * 255))"
            default: command = "RMS\(Int(value * 127 - 127))"
            }
        default: throw RigError.unsupportedOperation("Unsupported Orion level")
        }
        try await withCATTransaction { try await sendSet(Array(command.utf8)) }
    }

    public func hamlibLevel(_ level: HamlibLevel, model: String) async throws -> Double {
        guard readableHamlibLevels(model: model).contains(level) else { throw RigError.unsupportedOperation("Unsupported Orion level") }
        return try await withCATTransaction {
            let prefix: String
            switch level {
            case .ifShift: prefix = "RMP"
            case .voxDelay: prefix = "TH"
            case .antiVOX: prefix = "TA"
            case .voxGain: prefix = "TG"
            case .audioGain: prefix = "UM"
            case .squelch: prefix = "RMS"
            case .attenuator: prefix = "RMT"
            case .cwPitch: prefix = "CT"
            case .rfPower: prefix = "TP"
            case .agc: prefix = "RMA"
            case .rfGain: prefix = "RMG"
            case .micGain: prefix = "TM"
            case .compressor: prefix = "TS"
            case .keySpeed: prefix = "CS"
            case .noiseReduction: prefix = radioModel == .eagle ? "RMNN" : "RMNB"
            case .preamp: prefix = "RME"
            default: throw RigError.unsupportedOperation("Unsupported Orion level")
            }
            try await sendQuery(Array(prefix.utf8))
            let reply = try await readResponse()
            guard let text = String(bytes: reply, encoding: .ascii), text.hasPrefix(prefix) else { throw RigError.invalidResponse }
            let number = text.dropFirst(prefix.count)
            if level == .preamp {
                guard number == "0" || number == "1" else { throw RigError.invalidResponse }
                return number == "1" ? (radioModel == .eagle ? 10 : 20) : 0
            }
            if level == .agc {
                let codes: [String: Double] = ["O": 0, "F": 2, "S": 3, "P": 4, "M": 5]
                guard let code = codes[String(number)] else { throw RigError.invalidResponse }
                if radioModel == .eagle, code != 2 && code != 3 && code != 5 { throw RigError.invalidResponse }
                return code
            }
            if level == .noiseReduction {
                guard number.count == 1, let value = Int(number), (0...9).contains(value) else { throw RigError.invalidResponse }
                return Double(value) / 10
            }
            if level == .rfGain || level == .micGain || level == .compressor || level == .keySpeed {
                guard let value = Int(number) else { throw RigError.invalidResponse }
                if level == .keySpeed {
                    guard (10...60).contains(value) else { throw RigError.invalidResponse }
                    return Double(value)
                }
                let maxValue = level == .compressor ? 9 : 100
                guard (0...maxValue).contains(value) else { throw RigError.invalidResponse }
                return Double(value) / Double(maxValue)
            }
            if level == .voxDelay {
                guard let seconds = Double(number), seconds.isFinite, (0...10).contains(seconds) else { throw RigError.invalidResponse }
                return (seconds * 10).rounded()
            }
            if level == .attenuator {
                guard number.count == 1, let stage = Int(number), (0...(radioModel == .eagle ? 1 : 3)).contains(stage) else { throw RigError.invalidResponse }
                return radioModel == .eagle ? Double(stage * 12) : Double([0, 6, 12, 18][stage])
            }
            if level == .cwPitch || level == .rfPower {
                guard let value = Int(number) else { throw RigError.invalidResponse }
                if level == .cwPitch {
                    guard (300...1200).contains(value) else { throw RigError.invalidResponse }
                    return Double(value)
                }
                guard (0...100).contains(value) else { throw RigError.invalidResponse }
                return Double(value) / 100
            }
            if level == .audioGain || level == .squelch || level == .voxGain {
                guard let value = Int(number) else { throw RigError.invalidResponse }
                switch level {
                case .audioGain:
                    guard (0...255).contains(value) else { throw RigError.invalidResponse }
                    return Double(value) / 255
                case .squelch:
                    guard (-127...0).contains(value) else { throw RigError.invalidResponse }
                    return Double(value + 127) / 127
                default:
                    guard (0...100).contains(value) else { throw RigError.invalidResponse }
                    return Double(value) / 100
                }
            }
            guard let value = Int(number), level != .antiVOX || (0...100).contains(value) else { throw RigError.invalidResponse }
            return level == .antiVOX ? Double(value) / 100 : Double(value)
        }
    }

    func setHamlibNoiseBlanker(_ enabled: Bool) async throws {
        try await withCATTransaction { try await sendSet(Array((enabled ? "RMNB4" : "RMNB0").utf8)) }
    }
}
