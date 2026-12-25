import Foundation

extension ElecraftProtocol {
    // MARK: - Power State

    /// Powers the radio on or places it in standby.
    ///
    /// Command: `PS1;` (power on) or `PS0;` (standby).
    ///
    /// - Parameter on: `true` to power on, `false` for standby
    /// - Throws: `RigError` if the command fails
    public func setPowerState(_ on: Bool) async throws {
        try await withCATTransaction {
            try await setPowerStateInTransaction(on)
        }
    }

    func setPowerStateInTransaction(_ on: Bool) async throws {
        let command = on ? "PS1" : "PS0"
        // PS is written without the ID; check (kenwood.c:409-410): a
        // radio going to standby won't answer it. Pre-v1.2.19 the K3 path
        // waited out the timeout for a reply here.
        try await sendSetCommand(command)
    }

    /// Returns `true` if the radio is powered on and responding.
    ///
    /// Queries `PS;` — `PS1` means on, `PS0` or timeout means off.
    ///
    /// - Returns: `true` if responding and powered on
    public func getPowerState() async throws -> Bool {
        try await withCATTransaction {
            try await getPowerStateInTransaction()
        }
    }

    func getPowerStateInTransaction() async throws -> Bool {
        do {
            try await sendCommand("PS")
            let response = try await receiveResponse()
            guard response.hasPrefix("PS"), response.count >= 3 else { return false }
            let idx = response.index(response.startIndex, offsetBy: 2)
            return response[idx] == "1"
        } catch {
            return false
        }
    }
}
