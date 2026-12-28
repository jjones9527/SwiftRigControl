import Foundation

// MARK: - Function toggles (Hamlib th_set_func / th_get_func)
//
// Hamlib 49d0aeb th.c: LOCK is `LK 1` / `LK 0` (th_set_kenwood_func) and
// reads back from `LK n` (th_get_kenwood_func, status = reply[3] != '0').
// Hamlib maps BC to beat shift (`NSFT`); the documented query is NSFT too.

extension THFamilyCAT: SupportsFunctions {

    /// Sets the key lock.
    /// - Parameters:
    ///   - function: `.lock`.
    ///   - enabled: Whether to lock.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   rejection or transport error.
    public func setFunction(_ function: RigFunction, enabled: Bool) async throws {
        guard function == .lock || function == .automaticRepeaterOffset || function == .beatCancel else { throw RigError.unsupportedOperation("\(function.rawValue) is not a TH-F function") }
        try await withCATTransaction {
            let prefix = function == .lock ? "LK" : function == .beatCancel ? "NSFT" : "ARO"
            let command = prefix + (enabled ? " 1" : " 0")
            try await sendCommand(command)
            let reply = try await readReplyFrame() // "OK" or the echo: a set ack, unchecked
            let accepted = function == .lock ? reply.hasPrefix("LK") : reply == command || reply == "OK"
            guard accepted else { throw RigError.commandFailed("Radio did not accept \(command) (replied \(reply))") }
        }
    }

    /// Reads the key lock.
    /// - Parameter function: `.lock`.
    /// - Returns: Whether the keys are locked.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   malformed-response or transport error.
    public func getFunction(_ function: RigFunction) async throws -> Bool {
        guard function == .lock || function == .automaticRepeaterOffset || function == .beatCancel else { throw RigError.unsupportedOperation("\(function.rawValue) is not a TH-F function") }
        return try await withCATTransaction {
            let prefix = function == .lock ? "LK" : function == .beatCancel ? "NSFT" : "ARO"
            try await sendCommand(prefix)
            let reply = try await receiveResponse()
            if function == .lock {
                let chars = Array(reply)
                guard chars.count == 4, String(chars[0..<3]) == "LK " else { throw RigError.invalidResponse }
                return chars[3] != "0"
            }
            guard reply == prefix + " 0" || reply == prefix + " 1" else { throw RigError.invalidResponse }
            return reply == prefix + " 1"
        }
    }
}


// Hamlib th.c: BAL maps knob positions 0...8 to (4-position)/4.
extension THFamilyCAT: SupportsHamlibLevels {
    public func readableHamlibLevels(model: String) -> Set<HamlibLevel> {
        ["Kenwood TH-F6A", "Kenwood TH-F7E"].contains(model) ? [.balance, .attenuator, .voxGain, .squelch, .voxDelay, .rfPower] : []
    }

    public func writableHamlibLevels(model: String) -> Set<HamlibLevel> {
        readableHamlibLevels(model: model)
    }

    public func setHamlibLevel(_ level: HamlibLevel, value: Double, model: String) async throws {
        guard writableHamlibLevels(model: model).contains(level) else {
            throw RigError.unsupportedOperation("Unsupported TH-F level")
        }
        guard value.isFinite else { throw RigError.invalidParameter("Invalid level") }
        try await withCATTransaction {
            let command: String
            if level == .voxDelay {
                guard value == value.rounded(), (2...30).contains(value) else { throw RigError.invalidParameter("VOXDELAY must be 2...30 tenths") }
                let milliseconds = value * 100
                let index = Self.thfVOXDelayMilliseconds.indices.min {
                    abs(Self.thfVOXDelayMilliseconds[$0] - milliseconds) < abs(Self.thfVOXDelayMilliseconds[$1] - milliseconds)
                } ?? 0
                command = "VXD \(index)"
            } else if level == .rfPower {
                guard (0...1).contains(value) else { throw RigError.invalidParameter("RFPOWER must be 0...1") }
                let band = try await thfControlBand()
                let power = 2 - Int((value * 2).rounded())
                command = "PC \(band),\(power)"
            } else if level == .squelch {
                guard (0...1).contains(value) else { throw RigError.invalidParameter("SQL must be 0...1") }
                let band = try await thfControlBand()
                command = String(format: "SQ %d,%02d", band, Int(value * 5))
            } else if level == .attenuator {
                command = "ATT \(value == 0 ? 0 : 1)"
            } else {
                guard (0...1).contains(value) else { throw RigError.invalidParameter("Level must be 0...1") }
                command = level == .voxGain ? "VXG \(Int(value * 9))" : "BAL \(4 - Int(value * 4))"
            }
            try await sendCommand(command)
            let reply = try await readReplyFrame() // "OK" or the echo: a set ack, unchecked
            guard reply == "OK" || reply == command else { throw RigError.commandFailed("\(level.rawValue) rejected") }
        }
    }

    public func hamlibLevel(_ level: HamlibLevel, model: String) async throws -> Double {
        guard readableHamlibLevels(model: model).contains(level) else {
            throw RigError.unsupportedOperation("Unsupported TH-F level")
        }
        return try await withCATTransaction {
            if level == .rfPower {
                let band = try await thfControlBand()
                let prefix = "PC \(band),"
                try await sendCommand("PC \(band)")
                let reply = try await receiveResponse()
                guard reply.hasPrefix(prefix), reply.count == prefix.count + 1,
                      let power = reply.last?.wholeNumberValue, (0...2).contains(power) else { throw RigError.invalidResponse }
                return 1 - Double(power) / 2
            }
            if level == .voxDelay {
                try await sendCommand("VXD")
                let reply = try await receiveResponse()
                guard reply.count == 5, reply.hasPrefix("VXD "), let digit = reply.last?.wholeNumberValue,
                      Self.thfVOXDelayMilliseconds.indices.contains(digit) else { throw RigError.invalidResponse }
                return (Self.thfVOXDelayMilliseconds[digit] / 100).rounded()
            }
            if level == .squelch {
                let band = try await thfControlBand()
                let prefix = "SQ \(band),"
                try await sendCommand("SQ \(band)")
                let reply = try await receiveResponse()
                guard reply.hasPrefix(prefix), reply.count == prefix.count + 2,
                      let digit = Int(reply.suffix(2)), (0...5).contains(digit),
                      reply.suffix(2).utf8.allSatisfy({ (48...57).contains($0) }) else { throw RigError.invalidResponse }
                return Double(digit) / 5
            }
            let prefix = level == .attenuator ? "ATT" : level == .voxGain ? "VXG" : "BAL"
            try await sendCommand(prefix)
            let reply = try await receiveResponse()
            guard reply.count == 5, reply.hasPrefix(prefix + " "),
                  let digit = reply.last?.wholeNumberValue else { throw RigError.invalidResponse }
            if level == .attenuator {
                guard digit <= 1 else { throw RigError.invalidResponse }
                return digit == 1 ? 20 : 0
            }
            if level == .voxGain {
                guard digit <= 9 else { throw RigError.invalidResponse }
                return Double(digit) / 9
            }
            guard digit <= 8 else { throw RigError.invalidResponse }
            return Double(4 - digit) / 4
        }
    }

    private static let thfVOXDelayMilliseconds: [Double] = [250, 500, 750, 1000, 1500, 2000, 3000]

    private func thfControlBand() async throws -> Int {
        try await sendCommand("BC")
        let reply = try await receiveResponse()
        guard reply == "BC 0" || reply == "BC 1", let band = reply.last?.wholeNumberValue else { throw RigError.invalidResponse }
        return band
    }
}
