import Foundation

extension ElecraftProtocol {
    // MARK: - Preamp

    /// Sets the preamplifier state.
    ///
    /// Command: `PAn;` — 0 = off, 1 = preamp on.
    ///
    /// The K2 has a single preamp stage. The K3/K4 have two stages; level 2 activates
    /// the second stage where supported.
    ///
    /// - Parameter level: 0 = off, 1 = Preamp 1, 2 = Preamp 2 (K3/K4 only)
    /// - Throws: `RigError.invalidParameter` for out-of-range values
    public func setPreamp(_ level: Int) async throws {
        try await withCATTransaction {
            try await setPreampInTransaction(level)
        }
    }

    func setPreampInTransaction(_ level: Int) async throws {
        if isK4 {
            guard (0...3).contains(level) else {
                throw RigError.invalidParameter("K4 preamp stage must be 0...3")
            }
            try await sendSetCommand("PA" + String(level) + (level == 0 ? "0" : "1"))
            return
        }
        // Legacy families retain their existing stage selection.
        let stages = max(2, capabilities.preampLevels.count)
        guard (0...stages).contains(level) else {
            throw RigError.invalidParameter("Preamp level must be 0 (off) through \(stages)")
        }
        let command = "PA\(level)"
        try await sendSetCommand(command)
    }

    /// Gets the current preamplifier state.
    ///
    /// Command: `PA;` — Response: `PAn;`
    ///
    /// - Returns: 0 = off, 1 = Preamp 1, 2 = Preamp 2
    /// - Throws: `RigError` if the command fails
    public func getPreamp() async throws -> Int {
        try await withCATTransaction {
            try await getPreampInTransaction()
        }
    }

    func getPreampInTransaction() async throws -> Int {
        try await sendCommand("PA")
        let response = try await receiveResponse()
        if isK4 {
            let fields = Array(response.dropFirst(2).utf8)
            guard response.hasPrefix("PA"), (1...2).contains(fields.count),
                  (48...51).contains(fields[0]) else { throw RigError.invalidResponse }
            let stage = Int(fields[0] - 48)
            if fields.count == 1 { return stage }
            guard fields[1] == 48 || fields[1] == 49 else { throw RigError.invalidResponse }
            return fields[1] == 49 ? stage : 0
        }
        // Response: PAn
        guard response.hasPrefix("PA"), response.count >= 3 else {
            throw RigError.invalidResponse
        }
        let idx = response.index(response.startIndex, offsetBy: 2)
        guard let value = Int(String(response[idx])) else { throw RigError.invalidResponse }
        return value
    }

    // MARK: - Attenuator

    /// Sets the front-end attenuator.
    ///
    /// Command: `RAnn;` — Elecraft attenuator step codes:
    /// - 00 = off
    /// - 01 = 10 dB (K2, K3/K3S/KX per Hamlib `k3.c:1964-1972`)
    /// - 02 = 20 dB (K2 only)
    ///
    /// This method accepts values in dB and maps them to the closest available step.
    /// Pass 0 to disable, 1–10 for the first step, 11–20 for the K2's
    /// second step (K3 family: the first step).
    ///
    /// K4 uses exact 3 dB steps from 0 through 21 (RA followed by dB and on/off).
    ///
    /// A K3S, recognised by the `R` in its `OM` reply whichever model it was
    /// connected as, takes 0, 5, 10 or 15 dB as `RAnn` in dB; 10 dB goes out
    /// as `RA01` from MCU 5.35, which keeps the saved per-band level
    /// (Hamlib `k3.c:2603-2614`, `elecraft.c:592-596` at 814b01163). The
    /// first call reads `OM` (and, for 10 dB, `RVM`).
    ///
    /// - Parameter dB: Attenuation in dB, 0–20 (K4: 0–21 in steps of 3;
    ///   K3S: 0, 5, 10 or 15)
    /// - Throws: `RigError.invalidParameter` for unsupported values
    public func setAttenuator(_ dB: Int) async throws {
        try await withCATTransaction {
            try await setAttenuatorInTransaction(dB)
        }
    }

    func setAttenuatorInTransaction(_ dB: Int) async throws {
        if isK4 {
            guard (0...21).contains(dB), dB.isMultiple(of: 3) else {
                throw RigError.invalidParameter("K4 attenuation must be 0...21 dB in steps of 3")
            }
            try await sendSetCommand(String(format: "RA%02d%d", dB, dB == 0 ? 0 : 1))
            return
        }
        if try await isK3SRFBoard() {
            guard [0, 5, 10, 15].contains(dB) else {
                throw RigError.invalidParameter("K3S attenuation must be 0, 5, 10 or 15 dB")
            }
            var setting = dB
            if dB == 10, try await mcuRevisionIsAtLeast(535) { setting = 1 }
            try await sendSetCommand(String(format: "RA%02d", setting))
            return
        }
        let code: Int
        switch dB {
        case 0:
            code = 0
        case 1...10:
            code = 1   // 10 dB on every Elecraft
        case 11...20:
            code = isK2 ? 2 : 1   // K2: 20dB step; K3/K4 has only one step
        default:
            throw RigError.invalidParameter("Unsupported attenuator level: \(dB) dB")
        }
        let command = String(format: "RA%02d", code)
        try await sendSetCommand(command)
    }

    /// Gets the current attenuator level.
    ///
    /// Command: `RA;` — Response: `RAnn;`
    ///
    /// K4 returns RAnnm (dB plus enable); disabled attenuation reads as zero.
    /// `RA01` is 10 dB on K2/K3/K3S/KX (Hamlib `k3_get_level`,
    /// k3.c:2209-2226). Through v1.3.1 the K3 family reported 6 dB.
    /// A K3S (`R` in `OM`) reports dB: `RA00`, `RA05`, `RA10`, `RA15`, with
    /// `RA01` for 10 dB (`k3.c:2921-2937` at 814b01163).
    ///
    /// - Returns: Attenuation in dB (0, 10, or 20 on the K2; K3S 0/5/10/15)
    /// - Throws: `RigError` if the command fails
    public func getAttenuator() async throws -> Int {
        try await withCATTransaction {
            try await getAttenuatorInTransaction()
        }
    }

    func getAttenuatorInTransaction() async throws -> Int {
        let k3s = try await isK3SRFBoard()
        try await sendCommand("RA")
        let response = try await receiveResponse()
        if isK4 {
            // Elecraft K4 Programmer's Reference: RAnnm, nn in dB, m on/off.
            let fields = Array(response.dropFirst(2).utf8)
            guard response.hasPrefix("RA"), fields.count == 3,
                  fields.allSatisfy({ (48...57).contains($0) }), fields[2] <= 49 else {
                throw RigError.invalidResponse
            }
            let dB = Int(fields[0] - 48) * 10 + Int(fields[1] - 48)
            guard dB <= 21, dB.isMultiple(of: 3) else { throw RigError.invalidResponse }
            return fields[2] == 49 ? dB : 0
        }
        if k3s {
            let digits = Array(response.dropFirst(2).utf8)
            guard response.hasPrefix("RA"), digits.count == 2, digits.allSatisfy({ (48...57).contains($0) }) else {
                throw RigError.invalidResponse
            }
            let level = Int(digits[0] - 48) * 10 + Int(digits[1] - 48)
            guard [0, 1, 5, 10, 15].contains(level) else { throw RigError.invalidResponse }
            return level == 1 ? 10 : level
        }
        // Response: RAnn
        guard response.hasPrefix("RA"), response.count >= 4 else {
            throw RigError.invalidResponse
        }
        let start = response.index(response.startIndex, offsetBy: 2)
        let end = response.index(start, offsetBy: 2)
        guard let code = Int(response[start..<end]) else { throw RigError.invalidResponse }
        switch code {
        case 0:  return 0
        case 1:  return 10
        default:
            guard isK2 else { throw RigError.invalidResponse }
            return 20
        }
    }

    // MARK: - AGC

    /// Sets the AGC speed.
    ///
    /// Command: `GTnnn;`
    ///
    /// K2 AGC codes:
    /// - 000 = Fast
    /// - 001 = Slow
    ///
    /// K3 family (K3, K3S, K4, KX2, KX3) AGC codes, per Hamlib
    /// `k3_set_level` / `k3_get_level` (k3.c:1939-1962, 2180-2207):
    /// - 000 = Off
    /// - 002 = Fast
    /// - 004 = Slow (`.medium` maps here too; there is no medium)
    ///
    /// Through v1.3.1 the K3 family sent `000`/`001`/`002`, so "fast"
    /// turned AGC off and "slow" selected fast.
    ///
    /// - Parameter speed: The desired AGC speed
    /// - Throws: `RigError.unsupportedOperation` for `.auto` on the K3
    ///   family (Hamlib returns `-RIG_EINVAL`), or `RigError` if the
    ///   command fails
    public func setAGC(_ speed: AGCSpeed) async throws {
        try await withCATTransaction {
            try await setAGCInTransaction(speed)
        }
    }

    func setAGCInTransaction(_ speed: AGCSpeed) async throws {
        let code: Int
        if isK2 {
            switch speed {
            case .fast, .auto:          code = 0
            case .medium, .slow, .off:  code = 1
            case .superfast: throw RigError.unsupportedOperation("Superfast AGC is not mapped")
            }
        } else {
            switch speed {
            case .off:             code = 0
            case .fast:            code = 2
            case .medium, .slow:   code = 4
            case .auto:
                throw RigError.unsupportedOperation("Elecraft K3-family radios have no automatic AGC")
            case .superfast: throw RigError.unsupportedOperation("Superfast AGC is not mapped")
            }
        }
        let command = String(format: "GT%03d", code)
        try await sendSetCommand(command)
    }

    /// Gets the current AGC speed.
    ///
    /// Command: `GT;` — Response: `GTnnn;`
    ///
    /// - Returns: The current AGC speed
    /// - Throws: `RigError` if the command fails
    public func getAGC() async throws -> AGCSpeed {
        try await withCATTransaction {
            try await getAGCInTransaction()
        }
    }

    /// Parses a K3 / K3S `GT` reply (Hamlib `d0b184f`, k3_get_level).
    ///
    /// The radio replies `GT00n` normally and `GT00nm` in K22 mode, where
    /// `m` is the AGC enable bit independent of the stored time constant
    /// `n` (2 = fast, 4 = slow). `m = 0` means AGC is off.
    static func parseK3AGC(_ response: String) throws -> AGCSpeed {
        let chars = Array(response)
        guard chars.count == 5 || chars.count == 6, response.hasPrefix("GT00") else {
            throw RigError.invalidResponse
        }
        let speed: AGCSpeed
        switch chars[4] {
        case "0": speed = .off
        case "2": speed = .fast
        case "4": speed = .slow
        default: throw RigError.invalidResponse
        }
        guard chars.count == 6 else { return speed }
        guard speed != .off, chars[5] == "0" || chars[5] == "1" else { throw RigError.invalidResponse }
        return chars[5] == "0" ? .off : speed
    }

    func getAGCInTransaction() async throws -> AGCSpeed {
        try await sendCommand("GT")
        let response = try await receiveResponse()
        if isK4 {
            switch response {
            case "GT0", "GT000", "GT0000", "GT0020", "GT0040": return .off
            case "GT1", "GT004", "GT0041": return .slow
            case "GT2", "GT002", "GT0021": return .fast
            default: throw RigError.invalidResponse
            }
        }
        if usesK3VerifiedWrites {
            return try Self.parseK3AGC(response)
        }
        // Response: GTnnn
        guard response.hasPrefix("GT"), response.count >= 5 else {
            throw RigError.invalidResponse
        }
        let start = response.index(response.startIndex, offsetBy: 2)
        let end = response.index(start, offsetBy: 3)
        guard let code = Int(response[start..<end]) else { throw RigError.invalidResponse }
        if isK2 {
            return code == 0 ? .fast : .slow
        } else {
            switch code {
            case 0:  return .off
            case 2:  return .fast
            case 4:  return .slow
            default: throw RigError.invalidResponse
            }
        }
    }


}
