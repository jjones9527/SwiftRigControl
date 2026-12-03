import Foundation

// MARK: - Function toggles (Hamlib tt565_set_func / tt565_get_func)
//
// Hamlib 49d0aeb orion.c:2083 and 2144: LOCK is `*AL` / `*AU` for the
// current VFO, read back with `?AU` → `@AL` or `@AU`. which_vfo resolves
// the current VFO from Hamlib's cached selection, which starts on A; the
// Orion has no VFO select command, so this always addresses VFO A.
// Hamlib's TUNER and VOX setters format the state with %c (a NUL or 0x01
// byte, not '0'/'1'), so they are not ported.

extension TenTecOrionProtocol: SupportsFunctions {

    /// Sets the VFO A lock.
    /// - Parameters:
    ///   - function: `.lock`.
    ///   - enabled: Whether to lock.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   transport error.
    public func setFunction(_ function: RigFunction, enabled: Bool) async throws {
        guard function == .lock else { throw RigError.unsupportedOperation("\(function.rawValue) is not mapped for the Orion") }
        try await withCATTransaction {
            try await sendSet([0x41, enabled ? 0x4C : 0x55])   // "AL" / "AU"
        }
    }

    /// Reads the VFO A lock.
    /// - Parameter function: `.lock`.
    /// - Returns: Whether VFO A is locked.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   malformed-response or transport error.
    public func getFunction(_ function: RigFunction) async throws -> Bool {
        guard function == .lock else { throw RigError.unsupportedOperation("\(function.rawValue) is not mapped for the Orion") }
        return try await withCATTransaction {
            try await sendQuery([0x41, 0x55])   // "?AU"
            let reply = try await readResponse()
            guard reply.count == 2, reply[0] == 0x41, reply[1] == 0x4C || reply[1] == 0x55 else {
                throw RigError.invalidResponse
            }
            return reply[1] == 0x4C
        }
    }
}
