import Foundation

// MARK: - Noise blanker and noise reduction
//
// Newcat puts the receiver digit first in both commands, as Hamlib's
// newcat_set_func / newcat_get_func do for every model (newcat.c:6258-6330,
// 6646-6680):
//
//   NB0n;   set noise blanker, n = 0 off / 1 on        NB0;  read -> NB0n;
//   NR0n;   set noise reduction, n = 0 off / 1 on      NR0;  read -> NR0n;
//   RL0nn;  noise-reduction level, 1-15 (1-11 FT-450)  RL0;  read -> RL0nn;
//
// Through v1.3.1 the blanker sent `NB0;` / `NB1;` and NR sent `NR0;`,
// `NR1;`, `NR2;`. `NB0;` and `NR0;` are reads, so "off" never turned
// anything off, and the "on" forms aren't valid set commands.
//
// Split out of YaesuCATProtocol+LevelControls.swift, which was over the
// 500-line cap.

extension YaesuCATProtocol {

    // MARK: - Noise Blanker

    /// Sets the noise blanker on or off.
    ///
    /// Command: `NB00;` (off) or `NB01;` (on). The blanker level is not
    /// set; Hamlib does that separately with `NL` (RIG_LEVEL_NB).
    ///
    /// - Parameter config: Noise blanker configuration
    /// - Throws: `RigError` if the command fails
    public func setNoiseBlanker(_ config: NoiseBlanker) async throws {
        try await withCATTransaction {
            try await setNoiseBlankerInTransaction(config)
        }
    }

    func setNoiseBlankerInTransaction(_ config: NoiseBlanker) async throws {
        switch config {
        case .off:
            try await sendSetCommand("NB00")
        case .enabled:
            try await sendSetCommand("NB01")
        }
    }

    /// Gets the noise blanker state.
    ///
    /// Command: `NB0;` — Response: `NB0n;`.
    ///
    /// - Returns: `.off`, or `.enabled(level: nil)` (the level isn't read)
    /// - Throws: `RigError` if the command fails
    public func getNoiseBlanker() async throws -> NoiseBlanker {
        try await withCATTransaction {
            try await getNoiseBlankerInTransaction()
        }
    }

    func getNoiseBlankerInTransaction() async throws -> NoiseBlanker {
        try await sendCommand("NB0")
        let response = try await receiveResponse()
        return try Self.parseOnOff(response, prefix: "NB0") ? .enabled(level: nil) : .off
    }

    /// Hamlib's NB function denotes mode 1, while our general noise-blanker
    /// control reports either mode as enabled.
    func hamlibNoiseBlankerModeOne() async throws -> Bool {
        try await withCATTransaction {
            try await sendCommand("NB0")
            let response = try await receiveResponse()
            guard ["NB00", "NB01", "NB02"].contains(response) else { throw RigError.invalidResponse }
            return response == "NB01"
        }
    }

    // MARK: - Noise Reduction

    /// Sets noise reduction.
    ///
    /// `.off` sends `NR00;`. `.enabled(level:)` sends `NR01;` then
    /// `RL0nn;`, with the 0–255 API level scaled to the radio's
    /// 1–``YaesuCATProtocol/Quirks/noiseReductionLevelMax`` (Hamlib
    /// `newcat_set_level` RIG_LEVEL_NR, `newcat.c:4549-4590`).
    ///
    /// - Parameter config: Noise reduction configuration
    /// - Throws: `RigError` if the command fails
    public func setNoiseReduction(_ config: NoiseReduction) async throws {
        try await withCATTransaction {
            try await setNoiseReductionInTransaction(config)
        }
    }

    func setNoiseReductionInTransaction(_ config: NoiseReduction) async throws {
        switch config {
        case .off:
            try await sendSetCommand("NR00")
        case .enabled(let level):
            try await sendSetCommand("NR01")
            let wire = max(1, Self.scale(level, from: 255, to: quirks.noiseReductionLevelMax))
            try await sendSetCommand(String(format: "RL0%02d", wire))
        }
    }

    /// Sets the NR level with `RL0nn;` alone, leaving NR on or off.
    ///
    /// This is Hamlib's `RIG_LEVEL_NR`: `fraction / step + 0.5` on the
    /// radio's 1–``YaesuCATProtocol/Quirks/noiseReductionLevelMax`` scale
    /// (`newcat.c:4549-4590`, `level_gran_yaesu.h:37`). Hamlib clamps to
    /// 1 only on the FT-450 and FT-991 and sends `RL000` elsewhere; we
    /// always send at least 1.
    ///
    /// - Parameter fraction: NR level, 0.0–1.0
    /// - Throws: `RigError` if the command fails
    public func setNoiseReductionLevel(_ fraction: Double) async throws {
        try await withCATTransaction {
            try await setNoiseReductionLevelInTransaction(fraction)
        }
    }

    func setNoiseReductionLevelInTransaction(_ fraction: Double) async throws {
        let maximum = quirks.noiseReductionLevelMax
        // Hamlib performs the division in single precision before adding 0.5.
        // This affects values at a step boundary, such as 0.5 on FT-991A.
        let step = Float(1) / Float(maximum)
        let scaled = Float(min(max(fraction, 0), 1)) / step
        let wire = min(max(1, Int(Double(scaled) + 0.5)), maximum)
        try await sendSetCommand(String(format: "RL0%02d", wire))
    }

    /// Reads the NR level with `RL0;`, whether or not NR is on.
    ///
    /// - Returns: NR level, 0.0–1.0 (`newcat.c:5761-5770`)
    /// - Throws: `RigError` if the command fails
    public func getNoiseReductionLevel() async throws -> Double {
        try await withCATTransaction {
            try await getNoiseReductionLevelInTransaction()
        }
    }

    func getNoiseReductionLevelInTransaction() async throws -> Double {
        let maximum = quirks.noiseReductionLevelMax
        return Double(min(max(try await readNoiseReductionWire(), 0), maximum)) / Double(maximum)
    }

    /// Sends `RL0;` and returns the raw level.
    private func readNoiseReductionWire() async throws -> Int {
        try await sendCommand("RL0")
        let reply = try await receiveResponse()
        guard reply.hasPrefix("RL0"), let wire = Int(reply.dropFirst(3)) else {
            throw RigError.invalidResponse
        }
        return wire
    }

    /// Gets noise reduction.
    ///
    /// Sends `NR0;` and, when NR is on, `RL0;` for the level, scaled back
    /// to 0–255.
    ///
    /// - Returns: `.off`, or `.enabled(level:)` with the 0–255 level
    /// - Throws: `RigError` if the command fails
    public func getNoiseReduction() async throws -> NoiseReduction {
        try await withCATTransaction {
            try await getNoiseReductionInTransaction()
        }
    }

    func getNoiseReductionInTransaction() async throws -> NoiseReduction {
        try await sendCommand("NR0")
        let state = try await receiveResponse()
        guard try Self.parseOnOff(state, prefix: "NR0") else { return .off }
        let wire = try await readNoiseReductionWire()
        return .enabled(level: Self.scale(wire, from: quirks.noiseReductionLevelMax, to: 255))
    }

    /// Parses `<prefix>n` (read without the `;`): `0` is off, `1` or `2`
    /// (NB2 on radios that have it) is on.
    static func parseOnOff(_ response: String, prefix: String) throws -> Bool {
        guard response.hasPrefix(prefix), response.count == prefix.count + 1 else {
            throw RigError.invalidResponse
        }
        switch response.last {
        case "0": return false
        case "1", "2": return true
        default: throw RigError.invalidResponse
        }
    }
}

// MARK: - NR switch (Hamlib RIG_FUNC_NR)

extension YaesuCATProtocol: NoiseReductionSwitch {
    /// `NR00` / `NR01` only; the `RL` level is left alone (`newcat.c:6290-6330`).
    func setNoiseReductionSwitch(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await sendSetCommand(enabled ? "NR01" : "NR00")
        }
    }
}
