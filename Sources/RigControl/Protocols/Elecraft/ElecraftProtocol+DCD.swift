import Foundation

extension ElecraftProtocol: SupportsDCD {
    /// Reads the selected receiver's busy status using the registered BY query.
    /// - Parameter vfo: A/Main; receiver B has no independent BY addressing.
    /// - Returns: True for BY1, false for BY0.
    /// - Throws: Unsupported receiver, malformed reply or transport errors.
    public func getDCD(vfo: VFO) async throws -> Bool {
        try await withCATTransaction {
            guard vfo == .a || vfo == .main else {
                throw RigError.unsupportedOperation("Elecraft BY addresses the selected receiver only")
            }
            // k2.c/k3.c register kenwood_get_dcd; its expected width is 3.
            try await sendCommand("BY")
            let reply = try await receiveResponse()
            switch reply {
            case "BY0": return false
            case "BY1": return true
            default: throw RigError.invalidResponse
            }
        }
    }
}
