import Foundation

extension THFamilyCAT: SupportsAntenna {
    /// Selects the external (1) or internal (2) receive antenna on TH-F6A/F7E.
    /// Band-dependent restrictions are enforced by the radio's native reply.
    /// - Parameter index: Logical antenna 1 or 2.
    /// - Throws: `RigError` for invalid choices or a rejected native command.
    public func selectAntenna(_ index: Int) async throws {
        try await withCATTransaction {
            guard (1...2).contains(index) else { throw RigError.invalidParameter("Antenna must be 1 or 2") }
            let command = "ANT \(index - 1)"
            // Hamlib th.c:2503, CR-terminated echoed setter (not desktop AN).
            try await sendCommand(command)
            guard try await receiveResponse() == command else { throw RigError.invalidResponse }
        }
    }

    /// Reads the TH-family logical antenna selection.
    /// - Returns: 1 for external, 2 for internal input.
    /// - Throws: `RigError` for malformed or rejected status.
    public func getAntenna() async throws -> Int {
        try await withCATTransaction {
            try await sendCommand("ANT")
            switch try await receiveResponse() {
            case "ANT 0": return 1
            case "ANT 1": return 2
            default: throw RigError.invalidResponse
            }
        }
    }
}
