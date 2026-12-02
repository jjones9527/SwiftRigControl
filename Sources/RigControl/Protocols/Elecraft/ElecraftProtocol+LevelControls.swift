import Foundation

// MARK: - AF, RF, microphone, compressor, monitor and squelch levels

/// Gain and squelch controls for Elecraft CAT radios.
///
/// ## K2 vs K3/K4 Differences
/// No Elecraft radio echoes SET commands. All set methods here go through
/// `sendSetCommand`, which waits the K2's inter-command delay on the K2 and
/// confirms the set with `ID;` on the K3 / K4 / KX series (v1.2.19).
///
/// ## Command Reference (Elecraft CAT)
/// - `AGnnn` — Set AF gain (000–255); `AG` — Get
/// - `RGnnn` — Set RF gain (000–255); `RG` — Get
/// - `SQnnn` — Set squelch (000–255); `SQ` — Get
extension ElecraftProtocol {

    // MARK: - AF Gain

    /// Sets the AF (audio) output gain.
    ///
    /// Command: `AGnnn;`. The 0–255 API level is scaled to the family's
    /// wire range (`afGainRange`): 0–250 on the K3/K3S (Hamlib
    /// `k3_set_level`, `k3.c:2008`), 0–60 on the KX2/KX3 (`kx3_set_level`,
    /// `k3.c:2402`). Through v1.3.1 it was sent unscaled, so half volume
    /// on a KX3 (`AG127`) was over twice the radio's maximum.
    ///
    /// K4 uses AG000–AG060 per its native programmer reference.
    ///
    /// - Parameter level: Gain level 0–255
    /// - Throws: `RigError` if the command fails
    public func setAFGain(_ level: Int) async throws {
        try await withCATTransaction {
            try await setAFGainInTransaction(level)
        }
    }

    func setAFGainInTransaction(_ level: Int) async throws {
        let command = String(format: "AG%03d", Self.toWire(level, afGainRange))
        try await sendSetCommand(command)
    }

    /// Gets the current AF gain.
    ///
    /// Command: `AG;` — Response: `AGnnn;`
    ///
    /// - Returns: Gain level 0–255
    /// - Throws: `RigError` if the command fails
    public func getAFGain() async throws -> Int {
        try await withCATTransaction {
            try await getAFGainInTransaction()
        }
    }

    func getAFGainInTransaction() async throws -> Int {
        try await sendCommand("AG")
        let response = try await receiveResponse()
        if isK4 {
            return Self.fromWire(try k4GainValue(response, prefix: "AG", count: 3), afGainRange)
        }
        // Response: AGnnn
        guard response.hasPrefix("AG"), response.count >= 5 else {
            throw RigError.invalidResponse
        }
        let start = response.index(response.startIndex, offsetBy: 2)
        let end = response.index(start, offsetBy: 3)
        guard let value = Int(response[start..<end]) else { throw RigError.invalidResponse }
        return Self.fromWire(value, afGainRange)
    }

    // MARK: - RF Gain

    /// Sets the RF gain.
    ///
    /// Command: `RGnnn;`. The 0–255 API level is scaled to
    /// `rfGainRange`: 0–250 on the K3/K3S (`k3.c:2012`), 190–250 on the
    /// KX2/KX3 (`kx3_set_level`, `k3.c:2397`).
    /// K4 instead uses RG-60 through RG-00 (minimum to maximum gain).
    ///
    /// - Parameter level: Gain level 0–255
    /// - Throws: `RigError` if the command fails
    public func setRFGain(_ level: Int) async throws {
        try await withCATTransaction {
            try await setRFGainInTransaction(level)
        }
    }

    func setRFGainInTransaction(_ level: Int) async throws {
        let value = Self.toWire(level, rfGainRange)
        // K4 requires the minus sign even at maximum gain (RG-00).
        let command = isK4 ? String(format: "RG-%02d", -value) : String(format: "RG%03d", value)
        try await sendSetCommand(command)
    }

    /// Gets the current RF gain.
    ///
    /// Command: `RG;` — Response: `RGnnn;`
    ///
    /// - Returns: Gain level 0–255
    /// - Throws: `RigError` if the command fails
    public func getRFGain() async throws -> Int {
        try await withCATTransaction {
            try await getRFGainInTransaction()
        }
    }

    func getRFGainInTransaction() async throws -> Int {
        try await sendCommand("RG")
        let response = try await receiveResponse()
        if isK4 {
            let reduction = try k4GainValue(response, prefix: "RG-", count: 2)
            return Self.fromWire(-reduction, rfGainRange)
        }
        // Response: RGnnn
        guard response.hasPrefix("RG"), response.count >= 5 else {
            throw RigError.invalidResponse
        }
        let start = response.index(response.startIndex, offsetBy: 2)
        let end = response.index(start, offsetBy: 3)
        guard let value = Int(response[start..<end]) else { throw RigError.invalidResponse }
        return Self.fromWire(value, rfGainRange)
    }

    private func k4GainValue(_ response: String, prefix: String, count: Int) throws -> Int {
        let digits = response.dropFirst(prefix.count)
        guard response.hasPrefix(prefix), digits.utf8.count == count,
              digits.utf8.allSatisfy({ (48...57).contains($0) }),
              let value = Int(digits), value <= 60 else {
            throw RigError.invalidResponse
        }
        return value
    }

    // MARK: - Microphone gain

    /// Sets microphone gain on the public 0–100 scale.
    /// Hamlib uses 0–60 on K3/K3S and 0–80 on KX; K4's reference specifies 0–80.
    public func setMicGain(_ level: Int) async throws {
        try await withCATTransaction {
            try await setMicGainInTransaction(level)
        }
    }

    func setMicGainInTransaction(_ level: Int) async throws {
        let maximum = try micGainMaximum()
        let raw = min(max(level, 0), 100) * maximum / 100
        try await sendSetCommand(String(format: "MG%03d", raw))
    }

    public func getMicGain() async throws -> Int {
        try await withCATTransaction {
            try await getMicGainInTransaction()
        }
    }

    func getMicGainInTransaction() async throws -> Int {
        let maximum = try micGainMaximum()
        try await sendCommand("MG")
        let response = try await receiveResponse()
        let digits = response.dropFirst(2)
        guard response.hasPrefix("MG"), digits.utf8.count == 3,
              digits.utf8.allSatisfy({ (48...57).contains($0) }),
              let raw = Int(digits), raw <= maximum else {
            throw RigError.invalidResponse
        }
        return (raw * 100 + maximum / 2) / maximum
    }

    private func micGainMaximum() throws -> Int {
        guard !isK2 else { throw RigError.unsupportedOperation("K2 microphone gain") }
        return family == .kx || isK4 ? 80 : 60
    }

    // MARK: - Speech compressor level

    /// Sets the public 0–100 compression level (CP 0–40; K4: 0–30).
    public func setCompressorLevel(_ level: Int) async throws {
        try await withCATTransaction {
            try await setCompressorLevelInTransaction(level)
        }
    }

    func setCompressorLevelInTransaction(_ level: Int) async throws {
        let maximum = try compressorMaximum()
        let raw = min(max(level, 0), 100) * maximum / 100
        try await sendSetCommand(String(format: "CP%03d", raw))
    }

    public func getCompressorLevel() async throws -> Int {
        try await withCATTransaction {
            try await getCompressorLevelInTransaction()
        }
    }

    func getCompressorLevelInTransaction() async throws -> Int {
        let maximum = try compressorMaximum()
        try await sendCommand("CP")
        let response = try await receiveResponse()
        let digits = response.dropFirst(2)
        guard response.hasPrefix("CP"), digits.utf8.count == 3,
              digits.utf8.allSatisfy({ (48...57).contains($0) }),
              let raw = Int(digits), raw <= maximum else {
            throw RigError.invalidResponse
        }
        return (raw * 100 + maximum / 2) / maximum
    }

    private func compressorMaximum() throws -> Int {
        guard !isK2 else { throw RigError.unsupportedOperation("K2 compressor level") }
        return isK4 ? 30 : 40
    }

    // MARK: - Monitor gain

    /// Sets monitor gain on the public 0–100 scale.
    /// ML 0–60 applies to the current mode, including K4's K3-compatible form.
    public func setMonitorGain(_ level: Int) async throws {
        try await withCATTransaction {
            try await setMonitorGainInTransaction(level)
        }
    }

    func setMonitorGainInTransaction(_ level: Int) async throws {
        guard !isK2 else { throw RigError.unsupportedOperation("K2 monitor gain") }
        let raw = min(max(level, 0), 100) * 60 / 100
        try await sendSetCommand(String(format: "ML%03d", raw))
    }

    public func getMonitorGain() async throws -> Int {
        try await withCATTransaction {
            try await getMonitorGainInTransaction()
        }
    }

    func getMonitorGainInTransaction() async throws -> Int {
        guard !isK2 else { throw RigError.unsupportedOperation("K2 monitor gain") }
        try await sendCommand("ML")
        let response = try await receiveResponse()
        let digits = response.dropFirst(2)
        guard response.hasPrefix("ML"), digits.utf8.count == 3,
              digits.utf8.allSatisfy({ (48...57).contains($0) }),
              let raw = Int(digits), raw <= 60 else {
            throw RigError.invalidResponse
        }
        return (raw * 100 + 30) / 60
    }

    // MARK: - Squelch

    /// Sets the squelch level.
    ///
    /// Command: `SQnnn;`. The 0–255 API level is scaled to
    /// `squelchRange`: 0–29 on the K3 family and KX2/KX3 (Hamlib
    /// `k3_set_level` / `k3_get_level` RIG_LEVEL_SQL, `k3.c:2004`, `2274`).
    /// K4 uses its native 0–40 range.
    /// Through v1.3.1 it was sent unscaled, so 30% squelch went out as
    /// `SQ076`, past the radio's maximum.
    ///
    /// - Parameter level: Squelch threshold 0 (open) – 255 (closed)
    /// - Throws: `RigError` if the command fails
    public func setSquelch(_ level: Int) async throws {
        try await withCATTransaction {
            try await setSquelchInTransaction(level)
        }
    }

    func setSquelchInTransaction(_ level: Int) async throws {
        let command = String(format: "SQ%03d", Self.toWire(level, squelchRange))
        try await sendSetCommand(command)
    }

    /// Gets the current squelch level.
    ///
    /// Command: `SQ;` — Response: `SQnnn;`
    ///
    /// - Returns: Squelch level 0–255
    /// - Throws: `RigError` if the command fails
    public func getSquelch() async throws -> Int {
        try await withCATTransaction {
            try await getSquelchInTransaction()
        }
    }

    func getSquelchInTransaction() async throws -> Int {
        try await sendCommand("SQ")
        let response = try await receiveResponse()
        if isK4 {
            let digits = response.dropFirst(2)
            guard response.hasPrefix("SQ"), digits.utf8.count == 3,
                  digits.utf8.allSatisfy({ (48...57).contains($0) }),
                  let value = Int(digits), value <= 40 else {
                throw RigError.invalidResponse
            }
            return Self.fromWire(value, squelchRange)
        }
        // Response: SQnnn
        guard response.hasPrefix("SQ"), response.count >= 5 else {
            throw RigError.invalidResponse
        }
        let start = response.index(response.startIndex, offsetBy: 2)
        let end = response.index(start, offsetBy: 3)
        guard let value = Int(response[start..<end]) else { throw RigError.invalidResponse }
        return Self.fromWire(value, squelchRange)
    }


}
