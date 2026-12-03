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
}
