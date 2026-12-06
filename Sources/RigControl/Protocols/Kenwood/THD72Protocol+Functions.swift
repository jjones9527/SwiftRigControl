import Foundation

// MARK: - Function toggles (Hamlib thd72/thd74/thd75 set_func, get_func)
//
// Hamlib 49d0aeb: TONE and TSQL are flags in the FO record of the current
// band — thd72_set_freq_item items 22/24 on the TH-D72, tone_enabled and
// ctcss_enabled on the TH-D74/D75 (thd74_set_func). The TH-D75 adds VOX
// as `VX n`, echoed back (thd75_set_func, thd75_get_func).

extension THD72Protocol: SupportsFunctions {

    private var functionLayout: KenwoodFOLayout { family == .thd72 ? .thd72 : .thd74 }

    /// Sets TONE, TSQL or (TH-D75) VOX on the current band.
    /// - Parameters:
    ///   - function: `.ctcssTone`, `.ctcssSquelch` or `.vox`.
    ///   - enabled: Whether to turn it on.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   rejection, malformed-response or transport error.
    public func setFunction(_ function: RigFunction, enabled: Bool) async throws {
        try await withCATTransaction {
            if (function == .automaticRepeaterOffset || function == .advancedInterceptionPoint), family == .thd72 {
                var fields = try await readLevelMenu()
                let index = function == .automaticRepeaterOffset ? 18 : selectedBand == .b ? 6 : 5
                fields[index] = enabled ? "1" : "0"
                let command = "MU " + fields.joined(separator: ",")
                try await sendCommand(command)
                guard try await receiveResponse() == command else { throw RigError.commandFailed("MU rejected") }
                return
            }
            if function == .vox, capabilities.supportedFunctions.contains(.vox) {
                let command = enabled ? "VX 1" : "VX 0"
                try await sendCommand(command)
                guard try await receiveResponse() == command else { throw RigError.commandFailed("VX rejected") }
                return
            }
            guard let flag = functionLayout.flagIndex(for: function) else {
                throw RigError.unsupportedOperation("\(function.rawValue) is not a TH-D7x function")
            }
            try await sendCommand("FO \(selectedBand == .b ? 1 : 0)")
            var fields = try functionLayout.parse(try await receiveResponse(), vfo: selectedBand)
            fields[flag] = enabled ? "1" : "0"
            let command = "FO " + fields.joined(separator: ",")
            try await sendCommand(command)
            guard try await receiveResponse() == command else { throw RigError.commandFailed("FO update rejected or mismatched") }
        }
    }

    /// Reads TONE, TSQL or (TH-D75) VOX on the current band.
    /// - Parameter function: `.ctcssTone`, `.ctcssSquelch` or `.vox`.
    /// - Returns: Whether the function is on.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   malformed-response or transport error.
    public func getFunction(_ function: RigFunction) async throws -> Bool {
        try await withCATTransaction {
            if (function == .automaticRepeaterOffset || function == .advancedInterceptionPoint), family == .thd72 {
                let fields = try await readLevelMenu()
                let index = function == .automaticRepeaterOffset ? 18 : selectedBand == .b ? 6 : 5
                guard fields[index] == "0" || fields[index] == "1" else { throw RigError.invalidResponse }
                return fields[index] == "1"
            }
            if function == .vox, capabilities.supportedFunctions.contains(.vox) {
                try await sendCommand("VX")
                switch try await receiveResponse() {
                case "VX 0": return false
                case "VX 1": return true
                default: throw RigError.invalidResponse
                }
            }
            guard let flag = functionLayout.flagIndex(for: function) else {
                throw RigError.unsupportedOperation("\(function.rawValue) is not a TH-D7x function")
            }
            try await sendCommand("FO \(selectedBand == .b ? 1 : 0)")
            return try functionLayout.parse(try await receiveResponse(), vfo: selectedBand)[flag] == "1"
        }
    }
}


// Hamlib 49d0aeb: TH-D72 menu items 9/13 and TH-D74/D75 VD.
extension THD72Protocol: SupportsHamlibLevels {
    public func readableHamlibLevels(model: String) -> Set<HamlibLevel> {
        switch model {
        case "Kenwood TH-D72", "Kenwood TH-D72A": return family == .thd72 ? [.voxDelay, .voxGain, .balance, .squelch] : []
        case "Kenwood TH-D74": return family == .thd74 ? [.voxDelay, .voxGain, .squelch, .attenuator] : []
        case "Kenwood TH-D75": return family == .thd74 ? [.voxDelay, .voxGain, .squelch, .audioGain] : []
        default: return []
        }
    }

    public func writableHamlibLevels(model: String) -> Set<HamlibLevel> {
        var levels = readableHamlibLevels(model: model)
        if family == .thd72 { levels.remove(.squelch) }
        return levels
    }

    public func setHamlibLevel(_ level: HamlibLevel, value: Double, model: String) async throws {
        guard writableHamlibLevels(model: model).contains(level) else {
            throw RigError.unsupportedOperation("Unsupported TH-D7x level")
        }
        guard value.isFinite else { throw RigError.invalidParameter("Invalid level") }
        try await withCATTransaction {
            if level == .attenuator {
                let band = selectedBand == .b ? 1 : 0
                let command = "RA \(band),\(value == 0 ? 0 : 1)"
                try await sendCommand(command)
                guard try await receiveResponse() == command else { throw RigError.commandFailed("RA rejected") }
                return
            }
            if level == .voxGain {
                guard (0...1).contains(value) else { throw RigError.invalidParameter("VOXGAIN must be 0...1") }
                let index = model == "Kenwood TH-D75" ? Int((value * 9).rounded()) : max(0, Int(value * 10 - 0.5))
                if family == .thd72 {
                    var fields = try await readLevelMenu()
                    fields[8] = String(index)
                    let command = "MU " + fields.joined(separator: ",")
                    try await sendCommand(command)
                    guard try await receiveResponse() == command else { throw RigError.commandFailed("MU rejected") }
                } else {
                    let command = "VG \(index)"
                    try await sendCommand(command)
                    guard try await receiveResponse() == command else { throw RigError.commandFailed("VG rejected") }
                }
                return
            }
            if level == .audioGain {
                guard (0...1).contains(value) else { throw RigError.invalidParameter("AF must be 0...1") }
                let command = String(format: "AG %03d", Int((value * 200).rounded()))
                try await sendCommand(command)
                guard try await receiveResponse() == command else { throw RigError.commandFailed("AG rejected") }
                return
            }
            if level == .squelch {
                guard (0...1).contains(value) else { throw RigError.invalidParameter("SQL must be 0...1") }
                let band = selectedBand == .b ? 1 : 0
                let command = "SQ \(band),\(Int((value * 5).rounded()))"
                try await sendCommand(command)
                guard try await receiveResponse() == command else { throw RigError.commandFailed("SQ rejected") }
                return
            }
            let index: Int
            if level == .balance {
                guard (0...1).contains(value) else { throw RigError.invalidParameter("BAL must be 0...1") }
                index = Int(value * 4)
            } else if model == "Kenwood TH-D75" {
                guard (3...30).contains(value) else { throw RigError.invalidParameter("VOXDELAY must be 3...30") }
                let requested = Int(value.rounded())
                index = Self.thd75Delays.indices.min {
                    abs(Self.thd75Delays[$0] - requested) < abs(Self.thd75Delays[$1] - requested)
                } ?? 0
            } else {
                guard (0...30_000).contains(value) else { throw RigError.invalidParameter("VOXDELAY must be 0...30000") }
                let requested = Int(value.rounded())
                index = requested > 20_000 ? 6 : requested > 10_000 ? requested / 10_000 + 3 : requested / 2_500
            }
            if family == .thd72 {
                var fields = try await readLevelMenu()
                fields[level == .balance ? 13 : 9] = String(index, radix: 16, uppercase: true)
                let command = "MU " + fields.joined(separator: ",")
                try await sendCommand(command)
                guard try await receiveResponse() == command else { throw RigError.commandFailed("MU rejected") }
            } else {
                let command = "VD \(index)"
                try await sendCommand(command)
                guard try await receiveResponse() == command else { throw RigError.commandFailed("VD rejected") }
            }
        }
    }

    public func hamlibLevel(_ level: HamlibLevel, model: String) async throws -> Double {
        guard readableHamlibLevels(model: model).contains(level) else {
            throw RigError.unsupportedOperation("Unsupported TH-D7x level")
        }
        return try await withCATTransaction {
            if level == .attenuator {
                let band = selectedBand == .b ? 1 : 0
                let prefix = "RA \(band),"
                try await sendCommand("RA \(band)")
                let reply = try await receiveResponse()
                guard reply == prefix + "0" || reply == prefix + "1" else { throw RigError.invalidResponse }
                return reply == prefix + "1" ? 1 : 0
            }
            if level == .voxGain {
                let index: Int
                if family == .thd72 {
                    let fields = try await readLevelMenu()
                    guard let value = Int(fields[8]), (0...9).contains(value) else { throw RigError.invalidResponse }
                    index = value
                } else {
                    try await sendCommand("VG")
                    let reply = try await receiveResponse()
                    guard reply.count == 4, reply.hasPrefix("VG "), let value = reply.last?.wholeNumberValue,
                          (0...9).contains(value) else { throw RigError.invalidResponse }
                    index = value
                }
                return Double(index) / 9
            }
            if level == .audioGain {
                try await sendCommand("AG")
                let reply = try await receiveResponse()
                let digits = reply.dropFirst(3)
                guard reply.hasPrefix("AG "), digits.count == 3, digits.utf8.allSatisfy({ (48...57).contains($0) }),
                      let value = Int(digits), value <= 200 else { throw RigError.invalidResponse }
                return Double(value) / 200
            }
            if level == .squelch {
                let band = selectedBand == .b ? 1 : 0
                try await sendCommand("SQ \(band)")
                let reply = try await receiveResponse()
                let prefix = "SQ \(band),"
                guard reply.hasPrefix(prefix), reply.count == prefix.count + 1,
                      let value = reply.last?.wholeNumberValue, (0...5).contains(value) else { throw RigError.invalidResponse }
                return Double(value) / 5
            }
            let index: Int
            if family == .thd72 {
                let fields = try await readLevelMenu()
                guard let value = Int(fields[level == .balance ? 13 : 9], radix: 16) else { throw RigError.invalidResponse }
                index = value
            } else {
                try await sendCommand("VD")
                let reply = try await receiveResponse()
                guard reply.count == 4, reply.hasPrefix("VD "), let value = reply.last?.wholeNumberValue else {
                    throw RigError.invalidResponse
                }
                index = value
            }
            if level == .balance {
                guard (0...4).contains(index) else { throw RigError.invalidResponse }
                return Double(index) / 4
            }
            let table = model == "Kenwood TH-D75" ? Self.thd75Delays : Self.legacyDelays
            guard table.indices.contains(index) else { throw RigError.invalidResponse }
            return Double(table[index])
        }
    }

    private static let legacyDelays = [2500, 5000, 7500, 10000, 15000, 20000, 30000]
    private static let thd75Delays = [3, 5, 8, 10, 15, 20, 30]

    private func readLevelMenu() async throws -> [String] {
        try await sendCommand("MU")
        let reply = try await receiveResponse()
        guard reply.hasPrefix("MU "), reply.count == 40 else { throw RigError.invalidResponse }
        let fields = reply.dropFirst(3).split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 19, fields.allSatisfy({ $0.count == 1 && Int($0, radix: 16) != nil }) else {
            throw RigError.invalidResponse
        }
        return fields
    }
}
