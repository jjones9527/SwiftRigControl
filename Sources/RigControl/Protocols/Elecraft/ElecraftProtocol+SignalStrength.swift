import Foundation

extension ElecraftProtocol {
    // MARK: - Signal Strength

    public func getSignalStrength() async throws -> SignalStrength {
        try await withCATTransaction {
            try await getSignalStrengthInTransaction()
        }
    }

    func getSignalStrengthInTransaction() async throws -> SignalStrength {
        let highResolution = try await usesHighResolutionSignalMeter()
        let cmd = highResolution ? "SMH" : "SM"
        try await sendCommand(cmd)
        let response = try await receiveResponse()

        let digits = response.dropFirst(cmd.count)
        guard response.hasPrefix(cmd), digits.utf8.count == (highResolution ? 3 : 4),
              digits.utf8.allSatisfy({ (48...57).contains($0) }),
              let rawValue = Int(digits) else {
            throw RigError.invalidResponse
        }

        if family != .k2 {
            // Hamlib K3_SM_CAL (also used by K3S/K4/KX2/KX3).
            // Values above the final calibration point clamp to S9+60.
            let table = highResolution ? Self.highResolutionSMCalibration : Self.standardSMCalibration
            let dB = table.value(forRaw: rawValue)
            return SignalStrength(dBRelativeToS9: Int(dB), raw: rawValue)
        }

        // Elecraft: 0-30 represents dB over S0
        // S0 to S9 = 54 dB (6 dB per S-unit)
        // So: S1 = 6 dB, S2 = 12 dB, ..., S9 = 54 dB
        let sUnits = min(rawValue / 6, 9)
        let overS9 = sUnits >= 9 ? max(rawValue - 54, 0) : 0

        return SignalStrength(sUnits: sUnits, overS9: overS9, raw: rawValue)
    }
    private func usesHighResolutionSignalMeter() async throws -> Bool {
        // The 4.37 threshold is for K3/K3S MCU firmware, not K4/KX versions.
        guard family == .k3, !isK4 else { return false }
        if let useHighResolutionSM { return useHighResolutionSM }
        try await sendCommand("RVM")
        let reply = try await receiveResponse()
        if reply == "?" {
            useHighResolutionSM = false
            return false
        }
        let version = Array(reply.dropFirst(3).utf8)
        guard reply.hasPrefix("RVM"), version.count == 5, version[2] == 46,
              [version[0], version[1], version[3], version[4]].allSatisfy({ (48...57).contains($0) }) else {
            throw RigError.invalidResponse
        }
        let major = Int(version[0] - 48) * 10 + Int(version[1] - 48)
        let minor = Int(version[3] - 48) * 10 + Int(version[4] - 48)
        let enabled = major > 4 || (major == 4 && minor >= 37)
        useHighResolutionSM = enabled
        return enabled
    }

    private static let highResolutionSMCalibration = FloatCalibrationTable([
        (0, -54), (5, -48), (9, -42), (14, -36), (22, -30), (24, -24),
        (28, -18), (33, -12), (38, -6), (42, 0), (47, 5), (53, 10),
        (58, 15), (63, 20), (68, 25), (73, 30), (78, 35), (83, 40),
        (88, 45), (93, 50), (98, 55), (103, 60)
    ])

    private static let standardSMCalibration = FloatCalibrationTable([
        (0, -54), (1, -42), (2, -36), (3, -24), (4, -12), (5, -6),
        (6, 0), (7, 10), (8, 15), (9, 20), (10, 30), (11, 35),
        (12, 40), (13, 50), (14, 55), (15, 60)
    ])

}
