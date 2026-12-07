import Foundation

extension TenTecLegacyProtocol: SupportsReceiverSettings {
    /// Pegasus has a local software tuning increment, with no CAT query.
    public var readableReceiverSettings: Set<ReceiverSetting> { supportsLocalTuningStep ? [.tuningStep] : [] }
    /// Pegasus's tuning increment is stored locally, matching Hamlib TT-550.
    public var writableReceiverSettings: Set<ReceiverSetting> { readableReceiverSettings }

    /// Reads the local Pegasus software increment without radio I/O.
    /// - Parameters:
    ///   - setting: Must be tuningStep on Pegasus.
    ///   - vfo: A/Main; the increment is global to this adapter.
    /// - Returns: The local increment in Hz, initially 100.
    /// - Throws: Unsupported model, setting or receiver.
    public func receiverSetting(_ setting: ReceiverSetting, vfo: VFO) async throws -> Int {
        guard readableReceiverSettings.contains(setting), vfo == .a || vfo == .main else {
            throw RigError.unsupportedOperation("No local tuning increment on this model/receiver")
        }
        return localTuningStep
    }

    /// Stores the Pegasus software increment without changing radio state.
    /// - Parameters:
    ///   - setting: Must be tuningStep on Pegasus.
    ///   - value: Positive increment in Hz.
    ///   - vfo: A/Main; the increment is global to this adapter.
    /// - Throws: Unsupported model/setting/receiver or invalid increment.
    public func setReceiverSetting(_ setting: ReceiverSetting, value: Int, vfo: VFO) async throws {
        guard writableReceiverSettings.contains(setting), vfo == .a || vfo == .main else {
            throw RigError.unsupportedOperation("No local tuning increment on this model/receiver")
        }
        guard value > 0 else { throw RigError.invalidParameter("Tuning increment must be positive") }
        // Hamlib 49d0aeb tt550.c:1533-1567 stores this in priv->stepsize.
        localTuningStep = value
    }
}

extension TenTecLegacyProtocol: SupportsHamlibLevels {
    public func readableHamlibLevels(model: String) -> Set<HamlibLevel> {
        if model == "Ten-Tec Jupiter (TT-538)", isJupiter {
            return [.audioGain, .rfGain, .squelch, .attenuator, .agc, .ifShift]
        }
        if model == "Ten-Tec RX-320", !isJupiter, !supportsLocalTuningStep {
            return [.audioGain, .agc]
        }
        return model == "Ten-Tec Pegasus (TT-550)" && supportsLocalTuningStep
            ? [.audioGain, .rfGain, .squelch, .noiseReduction, .rfPower, .voxGain, .voxDelay, .antiVOX, .compressor, .attenuator, .micGain, .keySpeed, .agc] : []
    }

    public func writableHamlibLevels(model: String) -> Set<HamlibLevel> {
        readableHamlibLevels(model: model)
    }

    public func setHamlibLevel(_ level: HamlibLevel, value: Double, model: String) async throws {
        guard writableHamlibLevels(model: model).contains(level) else { throw RigError.unsupportedOperation("Unsupported level for \(model)") }
        guard value.isFinite else { throw RigError.invalidParameter("Invalid level") }
        if model == "Ten-Tec RX-320" {
            let bytes: [UInt8]
            switch level {
            case .audioGain:
                guard (0...1).contains(value) else { throw RigError.invalidParameter("Level must be 0...1") }
                bytes = [0x43, 0x7F, UInt8((1 - value) * 63), 0x0D]
            case .agc:
                guard [2.0, 3.0, 5.0].contains(value) else { throw RigError.invalidParameter("RX-320 AGC must be FAST, MEDIUM or SLOW") }
                bytes = [0x47, value == 3 ? 0x31 : value == 5 ? 0x32 : 0x33, 0x0D]
            default: throw RigError.unsupportedOperation("Unsupported RX-320 level")
            }
            try await withCATTransaction {
                try await transport.write(Data(bytes))
                cachedHamlibLevels[level] = value
            }
            return
        }
        if model == "Ten-Tec Jupiter (TT-538)" {
            if level == .ifShift {
                guard value.rounded() == value, (-8192...8192).contains(value) else { throw RigError.invalidParameter("Jupiter IF must be -8192...8192 Hz") }
                let raw = UInt16(bitPattern: Int16(value))
                try await withCATTransaction {
                    try await transport.write(Data([0x2A, 0x50, UInt8(raw >> 8), UInt8(raw & 0xFF), 0x0D]))
                }
                return
            }
            let code: UInt8
            let prefix: UInt8
            switch level {
            case .audioGain, .rfGain, .squelch:
                guard (0...1).contains(value) else { throw RigError.invalidParameter("Level must be 0...1") }
                prefix = level == .audioGain ? 0x55 : level == .rfGain ? 0x49 : 0x48
                code = UInt8((level == .rfGain ? 1 - value : value) * 127)
            case .attenuator:
                guard value == 0 || value == 15 else { throw RigError.invalidParameter("Jupiter ATT must be 0 or 15") }
                prefix = 0x4A
                code = value == 0 ? 0x30 : 0x31
            case .agc:
                guard [2.0, 3.0, 5.0].contains(value) else { throw RigError.invalidParameter("Jupiter AGC must be FAST, MEDIUM or SLOW") }
                prefix = 0x47
                code = value == 2 ? 0x33 : value == 3 ? 0x31 : 0x32
            default: throw RigError.unsupportedOperation("Unsupported Jupiter level")
            }
            try await withCATTransaction { try await transport.write(Data([0x2A, prefix, code, 0x0D])) }
            return
        }
        let bytes: [UInt8]
        if level == .voxDelay {
            guard value.rounded() == value, (0...55).contains(value) else { throw RigError.invalidParameter("VOXDELAY must be 0...55 tenths") }
            let count = min(255, Int((value / 0.214).rounded()))
            bytes = [0x55, 0x48, UInt8(count), 0x0D]
        } else if level == .agc {
            guard value.rounded() == value, (0...5).contains(value) else { throw RigError.invalidParameter("Invalid AGC") }
            let mode: UInt8 = value >= 3 ? 0x33 : value < 2 ? 0x31 : 0x32
            bytes = [0x47, mode, 0x0D]
        } else if level == .keySpeed {
            guard value.rounded() == value, (1...60).contains(value) else { throw RigError.invalidParameter("KEYSPD must be 1...60") }
            let dit = Int(0.50 / (value * 0.4166 * 0.0001667))
            let dah = dit * 3
            bytes = [0x45, UInt8(dit >> 8), UInt8(dit & 0xFF), UInt8(dah >> 8), UInt8(dah & 0xFF), UInt8(dit >> 8), UInt8(dit & 0xFF), 0x0D]
        } else if level == .attenuator {
            guard value >= 0, value <= Double(Int32.max), value.rounded() == value else { throw RigError.invalidParameter("Invalid ATT") }
            bytes = [0x42, value < 15 ? 0x30 : 0x31, 0x0D]
        } else {
            guard (0...1).contains(value) else { throw RigError.invalidParameter("Level must be 0...1") }
            let prefix: [UInt8]
            let scale: Double
            switch level {
            case .audioGain: prefix = [0x56]; scale = 255
            case .rfGain: prefix = [0x41]; scale = 255
            case .squelch: prefix = [0x53]; scale = 19
            case .noiseReduction: prefix = [0x44]; scale = 7
            case .rfPower: prefix = [0x50]; scale = 255
            case .voxGain: prefix = [0x55, 0x47]; scale = 255
            case .antiVOX: prefix = [0x55, 0x41]; scale = 255
            case .compressor: prefix = [0x59]; scale = 127
            case .micGain: prefix = [0x4F, 0x31, 0]; scale = 15
            default: throw RigError.unsupportedOperation("Unsupported Pegasus level")
            }
            bytes = prefix + [UInt8(value * scale), 0x0D]
        }
        try await withCATTransaction {
            try await transport.write(Data(bytes))
            cachedHamlibLevels[level] = value
        }
    }

    /// Jupiter queries the radio; Pegasus and RX-320 return the last
    /// successfully written value, or the backend's initial value.
    public func hamlibLevel(_ level: HamlibLevel, model: String) async throws -> Double {
        guard readableHamlibLevels(model: model).contains(level) else { throw RigError.unsupportedOperation("Unsupported level for \(model)") }
        if model == "Ten-Tec Jupiter (TT-538)" {
            return try await withCATTransaction {
                let prefix: UInt8
                switch level {
                case .audioGain: prefix = 0x55
                case .rfGain: prefix = 0x49
                case .squelch: prefix = 0x48
                case .attenuator: prefix = 0x4A
                case .agc: prefix = 0x47
                case .ifShift: prefix = 0x50
                default: throw RigError.unsupportedOperation("Unsupported Jupiter level")
                }
                try await transport.write(Data([0x3F, prefix, 0x0D]))
                let length = level == .ifShift ? 4 : 3
                let reply = [UInt8](try await transport.readExact(count: length, timeout: 2))
                guard reply.count == length, reply[0] == prefix, reply[length - 1] == 0x0D else { throw RigError.invalidResponse }
                let raw = reply[1]
                switch level {
                case .ifShift:
                    let bits = (UInt16(raw) << 8) | UInt16(reply[2])
                    let value = Int(Int16(bitPattern: bits))
                    guard (-8192...8192).contains(value) else { throw RigError.invalidResponse }
                    return Double(value)
                case .audioGain, .squelch:
                    guard raw <= 127 else { throw RigError.invalidResponse }
                    return Double(raw) / 127
                case .rfGain:
                    guard raw <= 127 else { throw RigError.invalidResponse }
                    return 1 - Double(raw) / 127
                case .attenuator:
                    guard raw == 0x30 || raw == 0x31 else { throw RigError.invalidResponse }
                    return raw == 0x30 ? 0 : 15
                case .agc:
                    guard (1...3).contains(raw & 0x0F) else { throw RigError.invalidResponse }
                    switch raw & 0x0F {
                    case 1: return 3
                    case 2: return 5
                    default: return 2
                    }
                default: throw RigError.invalidResponse
                }
            }
        }
        return try await withCATTransaction { cachedHamlibLevels[level] ?? (level == .agc ? (model == "Ten-Tec RX-320" ? 5 : 2) : 0) }
    }
}

extension TenTecLegacyProtocol: SupportsFunctions {
    public func setFunction(_ function: RigFunction, enabled: Bool) async throws {
        if isJupiter, function == .autoNotch {
            try await setJupiterNoiseFunction(2, enabled: enabled)
            return
        }
        guard supportsLocalTuningStep, function == .vox || function == .autoNotch else {
            throw RigError.unsupportedOperation("Unsupported Pegasus function")
        }
        try await withCATTransaction {
            let command = function == .vox ? "U\(enabled ? 1 : 0)" : "K\(cachedPegasusNR ? 1 : 0)\(enabled ? 1 : 0)"
            try await transport.write(Data((command + "\r").utf8))
            if function == .vox { cachedPegasusVOX = enabled } else { cachedPegasusANF = enabled }
        }
    }

    public func getFunction(_ function: RigFunction) async throws -> Bool {
        if isJupiter, function == .autoNotch {
            return try await jupiterNoiseFunction(2)
        }
        guard supportsLocalTuningStep, function == .vox || function == .autoNotch else {
            throw RigError.unsupportedOperation("Unsupported Pegasus function")
        }
        return try await withCATTransaction { function == .vox ? cachedPegasusVOX : cachedPegasusANF }
    }

    func setPegasusNoiseReduction(_ enabled: Bool) async throws {
        guard supportsLocalTuningStep else { throw RigError.unsupportedOperation("Unsupported Pegasus function") }
        try await withCATTransaction {
            let command = "K\(enabled ? 1 : 0)\(cachedPegasusANF ? 1 : 0)\r"
            try await transport.write(Data(command.utf8))
            cachedPegasusNR = enabled
        }
    }

    func pegasusNoiseReduction() async throws -> Bool {
        guard supportsLocalTuningStep else { throw RigError.unsupportedOperation("Unsupported Pegasus function") }
        return try await withCATTransaction { cachedPegasusNR }
    }

    /// The Jupiter reports NB strength, NR and ANF in one binary reply.
    /// On the observed firmware the latter two fields are reversed from
    /// the programmer guide, as documented in Hamlib's tt538 backend.
    private func readJupiterNoiseState() async throws -> [UInt8] {
        try await transport.write(Data([0x3F, 0x4B, 0x0D]))
        let response = [UInt8](try await transport.readExact(count: 5, timeout: 2))
        guard response.count == 5, response[0] == 0x4B, response[4] == 0x0D,
              response[1] <= 7, response[2] <= 1, response[3] <= 1 else { throw RigError.invalidResponse }
        return Array(response[1...3])
    }

    func jupiterNoiseFunction(_ index: Int) async throws -> Bool {
        guard isJupiter, (0...2).contains(index) else {
            throw RigError.unsupportedOperation("Unsupported Jupiter function")
        }
        return try await withCATTransaction { try await readJupiterNoiseState()[index] != 0 }
    }

    func setJupiterNoiseFunction(_ index: Int, enabled: Bool) async throws {
        guard isJupiter, (0...2).contains(index) else {
            throw RigError.unsupportedOperation("Unsupported Jupiter function")
        }
        try await withCATTransaction {
            var state = try await readJupiterNoiseState()
            // A write encodes NB strength in bits 1...3 and its enable in bit 0.
            state[0] = index == 0 ? (enabled ? 5 : 1) : (state[0] << 1) | 1
            if index != 0 { state[index] = enabled ? 1 : 0 }
            try await transport.write(Data([0x2A, 0x4B] + state + [0x0D]))
        }
    }
}
