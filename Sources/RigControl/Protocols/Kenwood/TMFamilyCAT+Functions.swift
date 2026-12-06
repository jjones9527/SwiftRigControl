import Foundation

// MARK: - Function toggles (Hamlib tmd710_set_func / tmd710_get_func)
//
// Hamlib 49d0aeb tmd710.c: TONE and TSQL are the tone/ct flags of the FO
// record of the control band (tmd710_resolve_vfo reads `BC` for the
// current VFO); LOCK is `LK 1` / `LK 0`, read back from `LK n`
// (tmd710_set_kenwood_func / tmd710_get_kenwood_func).

extension TMFamilyCAT: SupportsFunctions {

    /// Sets TONE, TSQL or LOCK.
    /// - Parameters:
    ///   - function: `.ctcssTone`, `.ctcssSquelch` or `.lock`.
    ///   - enabled: Whether to turn it on.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   rejection, malformed-response or transport error.
    public func setFunction(_ function: RigFunction, enabled: Bool) async throws {
        try await withCATTransaction {
            if function == .automaticRepeaterOffset || function == .advancedInterceptionPoint || function == .scanResume {
                var fields = try await readRepeaterMenu()
                if function == .automaticRepeaterOffset {
                    fields[22] = enabled ? "1" : "0"
                } else if function == .scanResume {
                    guard ["0", "1", "2"].contains(fields[35]) else { throw RigError.invalidResponse }
                    fields[35] = enabled ? "0" : "1"
                } else {
                    fields[10] = enabled ? "1" : "0"
                    fields[11] = enabled ? "1" : "0"
                }
                try await sendEchoedCommand("MU " + fields.joined(separator: ","))
                return
            }
            if function == .lock {
                try await sendEchoedCommand(enabled ? "LK 1" : "LK 0")
                return
            }
            let layout = KenwoodFOLayout.tm
            guard let flag = layout.flagIndex(for: function) else {
                throw RigError.unsupportedOperation("\(function.rawValue) is not a TM-family function")
            }
            let vfo = try await controlBandInTransaction()
            try await sendCommand("FO \(vfo == .b ? 1 : 0)")
            var fields = try layout.parse(try await receiveResponse(), vfo: vfo)
            fields[flag] = enabled ? "1" : "0"
            try await sendEchoedCommand("FO " + fields.joined(separator: ","))
        }
    }

    /// Reads TONE, TSQL or LOCK.
    /// - Parameter function: `.ctcssTone`, `.ctcssSquelch` or `.lock`.
    /// - Returns: Whether the function is on.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   malformed-response or transport error.
    public func getFunction(_ function: RigFunction) async throws -> Bool {
        try await withCATTransaction {
            if function == .automaticRepeaterOffset || function == .advancedInterceptionPoint || function == .scanResume {
                let fields = try await readRepeaterMenu()
                if function == .automaticRepeaterOffset { return fields[22] == "1" }
                if function == .scanResume {
                    guard ["0", "1", "2"].contains(fields[35]) else { throw RigError.invalidResponse }
                    return fields[35] == "0"
                }
                guard [fields[10], fields[11]].allSatisfy({ $0 == "0" || $0 == "1" }) else { throw RigError.invalidResponse }
                return fields[10] == "1" || fields[11] == "1"
            }
            if function == .lock {
                try await sendCommand("LK")
                let reply = Array(try await receiveResponse())
                guard reply.count == 4, String(reply[0..<3]) == "LK " else { throw RigError.invalidResponse }
                return reply[3] != "0"
            }
            let layout = KenwoodFOLayout.tm
            guard let flag = layout.flagIndex(for: function) else {
                throw RigError.unsupportedOperation("\(function.rawValue) is not a TM-family function")
            }
            let vfo = try await controlBandInTransaction()
            try await sendCommand("FO \(vfo == .b ? 1 : 0)")
            return try layout.parse(try await receiveResponse(), vfo: vfo)[flag] == "1"
        }
    }

    /// Hamlib tmd710.c MU record: P23 is automatic repeater offset.
    func readRepeaterMenu() async throws -> [String] {
        try await sendCommand("MU")
        let fields = try await receiveMenuRecord()
        guard fields[22] == "0" || fields[22] == "1" else { throw RigError.invalidResponse }
        return fields
    }

    /// Reads and validates one 42-field `MU` reply (tmd710_scan_mu).
    func receiveMenuRecord() async throws -> [String] {
        let reply = try await receiveResponse()
        guard reply.hasPrefix("MU "), reply.utf8.count <= 127 else { throw RigError.invalidResponse }
        let fields = reply.dropFirst(3).split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 42 else { throw RigError.invalidResponse }
        for (index, field) in fields.enumerated() {
            let isHex = (28...33).contains(index)
            guard !field.isEmpty, field.count <= 2,
                  field.utf8.allSatisfy({ byte in
                      (48...57).contains(byte) || (isHex && (65...70).contains(byte))
                  }) else { throw RigError.invalidResponse }
        }
        return fields
    }
}

extension TMFamilyCAT: SupportsHamlibLevels {
    public func readableHamlibLevels(model: String) -> Set<HamlibLevel> {
        ["Kenwood TM-D710(G)", "Kenwood TM-V71(A)"].contains(model) ? [.squelch, .rfPower] : []
    }

    public func writableHamlibLevels(model: String) -> Set<HamlibLevel> {
        readableHamlibLevels(model: model)
    }

    public func setHamlibLevel(_ level: HamlibLevel, value: Double, model: String) async throws {
        guard writableHamlibLevels(model: model).contains(level) else { throw RigError.unsupportedOperation("Unsupported TM level") }
        guard value.isFinite, (0...1).contains(value) else { throw RigError.invalidParameter("Level must be 0...1") }
        try await withCATTransaction {
            let band = try await controlBandInTransaction() == .b ? 1 : 0
            let command = level == .squelch ? String(format: "SQ %d,%02X", band, Int(value * 31)) : "PC \(band),\(Int((1 - value) * 2))"
            try await sendEchoedCommand(command)
        }
    }

    public func hamlibLevel(_ level: HamlibLevel, model: String) async throws -> Double {
        guard readableHamlibLevels(model: model).contains(level) else { throw RigError.unsupportedOperation("Unsupported TM level") }
        return try await withCATTransaction {
            let band = try await controlBandInTransaction() == .b ? 1 : 0
            let code = level == .squelch ? "SQ" : "PC"
            try await sendCommand("\(code) \(band)")
            let reply = try await receiveResponse()
            let prefix = "\(code) \(band),"
            let digits = reply.dropFirst(prefix.count)
            if level == .rfPower {
                guard reply.hasPrefix(prefix), digits.count == 1, let value = Int(digits), (0...2).contains(value) else { throw RigError.invalidResponse }
                return 1 - Double(value) / 2
            }
            guard reply.hasPrefix(prefix), digits.count == 2,
                  digits.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }),
                  let value = Int(digits, radix: 16), value <= 31 else { throw RigError.invalidResponse }
            return Double(value) / 31
        }
    }
}
