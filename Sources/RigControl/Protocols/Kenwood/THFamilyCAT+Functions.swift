import Foundation

// MARK: - Function toggles (Hamlib th_set_func / th_get_func)
//
// Hamlib 49d0aeb th.c: LOCK is `LK 1` / `LK 0` (th_set_kenwood_func) and
// reads back from `LK n` (th_get_kenwood_func, status = reply[3] != '0').
// TH-F6A and TH-F7E also declare ARO and BC, which have no RigFunction.

extension THFamilyCAT: SupportsFunctions {

    /// Sets the key lock.
    /// - Parameters:
    ///   - function: `.lock`.
    ///   - enabled: Whether to lock.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   rejection or transport error.
    public func setFunction(_ function: RigFunction, enabled: Bool) async throws {
        guard function == .lock else { throw RigError.unsupportedOperation("\(function.rawValue) is not a TH-F function") }
        try await withCATTransaction {
            let command = enabled ? "LK 1" : "LK 0"
            try await sendCommand(command)
            let reply = try await receiveResponse()
            guard reply.hasPrefix("LK") else { throw RigError.commandFailed("Radio did not accept \(command) (replied \(reply))") }
        }
    }

    /// Reads the key lock.
    /// - Parameter function: `.lock`.
    /// - Returns: Whether the keys are locked.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   malformed-response or transport error.
    public func getFunction(_ function: RigFunction) async throws -> Bool {
        guard function == .lock else { throw RigError.unsupportedOperation("\(function.rawValue) is not a TH-F function") }
        return try await withCATTransaction {
            try await sendCommand("LK")
            let reply = Array(try await receiveResponse())
            guard reply.count == 4, String(reply[0..<3]) == "LK " else { throw RigError.invalidResponse }
            return reply[3] != "0"
        }
    }
}
