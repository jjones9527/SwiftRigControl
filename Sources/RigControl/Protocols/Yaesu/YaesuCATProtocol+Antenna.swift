import Foundation

extension YaesuCATProtocol {
    /// Selects ANT 1 or ANT 2 on the explicitly mapped FT-950 and FTDX-1200.
    /// Preserves menu settings, including the FTDX-1200 ANT2 receive-only option.
    /// - Parameter index: Antenna number, 1 or 2.
    /// - Throws: `RigError` for an unmapped model, invalid index or radio rejection.
    public func selectAntenna(_ index: Int) async throws {
        try await withCATTransaction {
            try requireAntennaProfile()
            guard (1...2).contains(index) else {
                throw RigError.invalidParameter("Antenna index must be 1 or 2")
            }
            // Both CAT manuals p.4: P1 fixed 0; P2 is the antenna number.
            // Hamlib 49d0aeb newcat.c:3932-4020 uses the same AN0n form.
            try await sendSetCommand("AN0\(index)")
        }
    }

    /// Reads ANT 1 or ANT 2 on the explicitly mapped FT-950 and FTDX-1200.
    /// This selection does not describe independent receive/transmit menu routing.
    /// - Returns: The selected antenna number, 1 or 2.
    /// - Throws: `RigError` for an unmapped model, malformed reply or transport failure.
    public func getAntenna() async throws -> Int {
        try await withCATTransaction {
            try requireAntennaProfile()
            try await sendCommand("AN0")
            let response = try await receiveResponse()
            // CAT manuals p.4: AN P1 P3 P4; P1 and P4 are fixed 0.
            switch response {
            case "AN010": return 1
            case "AN020": return 2
            default: throw RigError.invalidResponse
            }
        }
    }

    private func requireAntennaProfile() throws {
        guard capabilities.antennaCount == 2,
              receiverSettingsModel == .ft950 || receiverSettingsModel == .ftdx1200 else {
            throw RigError.unsupportedOperation("Antenna selection is not mapped for this Yaesu model")
        }
    }
}
