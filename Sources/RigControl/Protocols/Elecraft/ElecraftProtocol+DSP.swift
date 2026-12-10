import Foundation

extension ElecraftProtocol {
    // MARK: - Noise Blanker

    /// Sets the noise blanker state.
    ///
    /// Command: `NBn;` — 0 = off, 1 = on.
    ///
    /// - Parameter config: Noise blanker configuration
    /// - Throws: `RigError` if the command fails
    public func setNoiseBlanker(_ config: NoiseBlanker) async throws {
        try await withCATTransaction {
            try await setNoiseBlankerInTransaction(config)
        }
    }

    func setNoiseBlankerInTransaction(_ config: NoiseBlanker) async throws {
        if isK4, case .enabled(let requestedLevel) = config, let level = requestedLevel {
            guard (0...15).contains(level) else {
                throw RigError.invalidParameter("K4 NB level must be 0...15")
            }
            try await sendSetCommand(String(format: "NB%02d1", level))
            return
        }
        // K4's short NB0/NB1 form preserves its stored level.
        switch config {
        case .off:
            try await sendSetCommand("NB0")
        case .enabled:
            try await sendSetCommand("NB1")
        }
    }

    /// Gets the current noise blanker state.
    ///
    /// Command: `NB;` — Response: `NBn;`
    ///
    /// - Returns: Current noise blanker configuration
    /// - Throws: `RigError` if the command fails
    public func getNoiseBlanker() async throws -> NoiseBlanker {
        try await withCATTransaction {
            try await getNoiseBlankerInTransaction()
        }
    }

    func getNoiseBlankerInTransaction() async throws -> NoiseBlanker {
        try await sendCommand("NB")
        let response = try await receiveResponse()
        if isK4 {
            // Accept legacy state-only replies without inventing a level.
            if response == "NB0" { return .off }
            if response == "NB1" { return .enabled() }
            let fields = Array(response.dropFirst(2).utf8)
            guard response.hasPrefix("NB"), fields.count == 3,
                  fields.allSatisfy({ (48...57).contains($0) }), fields[2] <= 49 else {
                throw RigError.invalidResponse
            }
            let level = Int(fields[0] - 48) * 10 + Int(fields[1] - 48)
            guard level <= 15 else { throw RigError.invalidResponse }
            return fields[2] == 49 ? .enabled(level: level) : .off
        }
        if usesK3VerifiedWrites {
            // K3/K3S: NBn, or NBn0 in the legacy level form; validate the
            // suffix before trusting the flag (Hamlib d0b184f).
            switch response {
            case "NB0", "NB00": return .off
            case "NB1", "NB10": return .enabled(level: 5)
            default: throw RigError.invalidResponse
            }
        }
        // Response: NBn
        guard response.hasPrefix("NB"), response.count >= 3 else {
            throw RigError.invalidResponse
        }
        let idx = response.index(response.startIndex, offsetBy: 2)
        return response[idx] == "1" ? .enabled(level: 5) : .off
    }

    // MARK: - Noise Reduction

    /// Sets the noise reduction state.
    ///
    /// Command: `NRn;` — 0 = off, 1 = on.
    ///
    /// K4 uses NRnnm: level 0–10 plus enable. Other families use on/off.
    ///
    /// - Parameter config: Noise reduction configuration
    /// - Throws: `RigError` if the command fails
    public func setNoiseReduction(_ config: NoiseReduction) async throws {
        try await withCATTransaction {
            try await setNoiseReductionInTransaction(config)
        }
    }

    func setNoiseReductionInTransaction(_ config: NoiseReduction) async throws {
        if isK4 {
            switch config {
            case .off:
                let state = try await readK4NoiseReduction()
                try await writeK4NoiseReduction(level: state.level, enabled: false)
            case .enabled(let level):
                guard (0...10).contains(level) else {
                    throw RigError.invalidParameter("K4 NR level must be 0...10")
                }
                try await writeK4NoiseReduction(level: level, enabled: true)
            }
            return
        }
        switch config {
        case .off:
            try await sendSetCommand("NR0")
        case .enabled:
            try await sendSetCommand("NR1")
        }
    }

    /// Gets the current noise reduction state.
    ///
    /// Command: `NR;` — Response: `NRn;`
    ///
    /// - Returns: Current noise reduction configuration
    /// - Throws: `RigError` if the command fails
    public func getNoiseReduction() async throws -> NoiseReduction {
        try await withCATTransaction {
            try await getNoiseReductionInTransaction()
        }
    }

    func getNoiseReductionInTransaction() async throws -> NoiseReduction {
        if isK4 {
            let state = try await readK4NoiseReduction()
            return state.enabled ? .enabled(level: state.level) : .off
        }
        try await sendCommand("NR")
        let response = try await receiveResponse()
        // Response: NRn
        guard response.hasPrefix("NR"), response.count >= 3 else {
            throw RigError.invalidResponse
        }
        let idx = response.index(response.startIndex, offsetBy: 2)
        return response[idx] == "1" ? .enabled(level: 5) : .off
    }

    /// Sets the K4 noise reduction level from 0...1, preserving its enabled state.
    /// Other Elecraft models do not support independent noise reduction levels.
    public func setNoiseReductionLevel(_ fraction: Double) async throws {
        try await withCATTransaction {
            try await setNoiseReductionLevelInTransaction(fraction)
        }
    }

    func setNoiseReductionLevelInTransaction(_ fraction: Double) async throws {
        guard isK4 else { throw RigError.unsupportedOperation("Independent NR level") }
        guard fraction.isFinite, (0...1).contains(fraction) else {
            throw RigError.invalidParameter("NR level must be 0...1")
        }
        let state = try await readK4NoiseReduction()
        try await writeK4NoiseReduction(level: Int(fraction * 10), enabled: state.enabled)
    }

    /// Returns the K4 stored noise reduction level from 0...1, including when disabled.
    /// Other Elecraft models do not support independent noise reduction levels.
    public func getNoiseReductionLevel() async throws -> Double {
        try await withCATTransaction {
            try await getNoiseReductionLevelInTransaction()
        }
    }

    func getNoiseReductionLevelInTransaction() async throws -> Double {
        guard isK4 else { throw RigError.unsupportedOperation("Independent NR level") }
        return Double(try await readK4NoiseReduction().level) / 10
    }

    private func writeK4NoiseReduction(level: Int, enabled: Bool) async throws {
        try await sendSetCommand(String(format: "NR%02d%d", level, enabled ? 1 : 0))
    }

    private func readK4NoiseReduction() async throws -> (level: Int, enabled: Bool) {
        try await sendCommand("NR")
        let response = try await receiveResponse()
        let fields = Array(response.dropFirst(2).utf8)
        guard response.hasPrefix("NR"), fields.count == 3,
              fields.allSatisfy({ (48...57).contains($0) }), fields[2] <= 49 else {
            throw RigError.invalidResponse
        }
        let level = Int(fields[0] - 48) * 10 + Int(fields[1] - 48)
        guard level <= 10 else { throw RigError.invalidResponse }
        return (level, fields[2] == 49)
    }

    // MARK: - IF Filter

    /// Sets the IF bandwidth (DSP filter).
    ///
    /// The K3/K4 support the `BW` command for IF bandwidth in 10 Hz steps (e.g. `BW0270` = 2700 Hz).
    /// The K2 uses the `FW` command. For simplicity this implementation uses three fixed
    /// filter slots mapped to common CW/SSB bandwidths:
    /// - `.filter1` → 2700 Hz (SSB wide)
    /// - `.filter2` → 2100 Hz (SSB medium)
    /// - `.filter3` → 500 Hz (CW/narrow)
    ///
    /// - Parameter filter: The desired filter slot
    /// - Throws: `RigError` if the command fails
    public func setIFFilter(_ filter: IFFilter) async throws {
        try await withCATTransaction {
            try await setIFFilterInTransaction(filter)
        }
    }

    func setIFFilterInTransaction(_ filter: IFFilter) async throws {
        let bwHz: Int
        switch filter {
        case .filter1: bwHz = 2700
        case .filter2: bwHz = 2100
        case .filter3: bwHz = 500
        }
        if isK2 {
            // K2 uses FW (filter width) command: FWnnnn in Hz
            let command = String(format: "FW%04d", bwHz)
            try await sendCommand(command)
            try await CATTransactionGate.pause(nanoseconds: k2CommandDelay)
        } else {
            // K3/K4 use BW command: BWnnnn in 10 Hz units
            let units = bwHz / 10
            let command = String(format: "BW%04d", units)
            try await sendSetCommand(command)
        }
    }

    /// Gets the current IF filter slot by reading the IF bandwidth.
    ///
    /// K3/K4: `BW;` — Response: `BWnnnn;` (10 Hz units)
    /// K2:    `FW;` — Response: `FWnnnn;` (Hz units)
    ///
    /// - Returns: The closest matching filter slot
    /// - Throws: `RigError` if the command fails
    public func getIFFilter() async throws -> IFFilter {
        try await withCATTransaction {
            try await getIFFilterInTransaction()
        }
    }

    func getIFFilterInTransaction() async throws -> IFFilter {
        let bwHz: Int
        if isK2 {
            try await sendCommand("FW")
            let response = try await receiveResponse()
            guard response.hasPrefix("FW"), response.count >= 6 else {
                throw RigError.invalidResponse
            }
            let start = response.index(response.startIndex, offsetBy: 2)
            let end = response.index(start, offsetBy: 4)
            guard let value = Int(response[start..<end]) else { throw RigError.invalidResponse }
            bwHz = value
        } else {
            try await sendCommand("BW")
            let response = try await receiveResponse()
            // Response: BWnnnn (10 Hz units)
            guard response.hasPrefix("BW"), response.count >= 6 else {
                throw RigError.invalidResponse
            }
            let start = response.index(response.startIndex, offsetBy: 2)
            let end = response.index(start, offsetBy: 4)
            guard let units = Int(response[start..<end]) else { throw RigError.invalidResponse }
            bwHz = units * 10
        }
        switch bwHz {
        case 0...999:    return .filter3   // narrow / CW
        case 1000...2399: return .filter2  // medium / SSB
        default:          return .filter1  // wide / SSB
        }
    }


}

// MARK: - NR switch (Hamlib RIG_FUNC_NR)

extension ElecraftProtocol: NoiseReductionSwitch {
    /// `NR0` / `NR1` on the K3 family and KX-series (Hamlib falls through to
    /// `kenwood_set_func`, `k3.c:3095`). Hamlib's K2 has no NR function
    /// (`k2.c:36`); a K2 gets the same frame, as before this change.
    ///
    /// The K4's `NRmmn` carries the level and the switch together, so the K4
    /// reads the stored level and writes it back unchanged with the new switch.
    /// The level is kept, but the frames differ from Hamlib's bare `NR1`.
    func setNoiseReductionSwitch(_ enabled: Bool) async throws {
        try await withCATTransaction {
            if isK4 {
                let state = try await readK4NoiseReduction()
                try await writeK4NoiseReduction(level: state.level, enabled: enabled)
            } else {
                try await sendSetCommand(enabled ? "NR1" : "NR0")
            }
        }
    }
}
