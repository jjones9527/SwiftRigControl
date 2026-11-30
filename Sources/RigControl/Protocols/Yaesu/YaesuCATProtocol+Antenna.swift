import Foundation

extension YaesuCATProtocol {
    /// Selects an antenna on the mapped FT-2000, FT-950, FTDX-1200 or FTDX-3000.
    /// Preserves antenna menu settings, including receive-only configurations.
    /// - Parameter index: Antenna number, 1 through the model's antenna count.
    ///   FT-2000 accepts its two transmit antennas; RX-only value 5 is not mapped.
    /// - Throws: `RigError` for an unmapped model, invalid index or radio rejection.
    public func selectAntenna(_ index: Int) async throws {
        try await withCATTransaction {
            let count = try antennaProfileCount()
            guard (1...count).contains(index) else {
                throw RigError.invalidParameter("Antenna index must be 1 through \(count)")
            }
            // Mapped CAT manuals p.4: P1 fixed 0; P2 is the antenna number.
            // Hamlib 49d0aeb newcat.c:3932 and ft3000.c:151 use AN0n.
            // The latter waits for an undocumented setter reply; retain ID verification.
            try await sendSetCommand("AN0\(index)")
        }
    }

    /// Reads the selected antenna on a mapped Yaesu model.
    /// FTDX-3000 ANT3 remains selection 3 even when menu 032 routes TX to ANT1/2.
    /// - Returns: The selected antenna number, independently of routing menus.
    ///   FT-2000 returns its transmit choice even when its RX-only input is active.
    /// - Throws: `RigError` for an unmapped model, malformed reply or transport failure.
    public func getAntenna() async throws -> Int {
        try await withCATTransaction {
            try await selectedAntennaInTransaction()
        }
    }

    private func selectedAntennaInTransaction() async throws -> Int {
        if receiverSettingsModel == .ft2000 {
            return try await ft2000AntennaRoutingInTransaction().current
        }
        let count = try antennaProfileCount()
        try await sendCommand("AN0")
        let response = try await receiveResponse()
        // All three CAT guides p.4: fixed selector 0 and trailing 0.
        for index in 1...count where response == "AN0\(index)0" { return index }
        throw RigError.invalidResponse
    }

    func ft2000AntennaRouting() async throws -> (current: Int, tx: Int, rx: Int) {
        try await withCATTransaction {
            try await ft2000AntennaRoutingInTransaction()
        }
    }

    private func ft2000AntennaRoutingInTransaction() async throws -> (current: Int, tx: Int, rx: Int) {
        guard receiverSettingsModel == .ft2000 else {
            throw RigError.unsupportedOperation("FT-2000 antenna routing is not mapped")
        }
        _ = try antennaProfileCount()
        try await sendCommand("AN0")
        // FT-2000 CAT guide EH025H124 p.4: P3=TX1/2, P4=RX off/on.
        // Hamlib 49d0aeb newcat.c:4023 reads P3 but ignores P4 and mirrors TX.
        switch try await receiveResponse() {
        case "AN010": return (1, 1, 1)
        case "AN011": return (1, 1, 5)
        case "AN020": return (2, 2, 2)
        case "AN021": return (2, 2, 5)
        default: throw RigError.invalidResponse
        }
    }

    // One transaction covers both selection and its conditional routing menu.
    // Manufacturer CAT table 2: EX0320=TRX, 1=R3/1, 2=R3/2.
    // Hamlib 49d0aeb ft3000.c:189 instead assumes RX3 and tests strlen>=7,
    // which excludes the documented six-byte AN0n0; reply. Do not copy it.
    func ftdx3000AntennaRouting() async throws -> (current: Int, tx: Int, rx: Int) {
        try await withCATTransaction {
            guard receiverSettingsModel == .ftdx3000 else {
                throw RigError.unsupportedOperation("FTDX-3000 antenna routing is not mapped")
            }
            let selected = try await selectedAntennaInTransaction()
            guard selected == 3 else { return (selected, selected, selected) }
            try await sendCommand("EX032")
            switch try await receiveResponse() {
            case "EX0320": return (3, 3, 3)
            case "EX0321": return (1, 1, 3)
            case "EX0322": return (2, 2, 3)
            default: throw RigError.invalidResponse
            }
        }
    }

    private func antennaProfileCount() throws -> Int {
        let count: Int
        switch receiverSettingsModel {
        case .ft2000, .ft950, .ftdx1200: count = 2
        case .ftdx3000: count = 3
        default:
            throw RigError.unsupportedOperation("Antenna selection is not mapped for this Yaesu model")
        }
        guard capabilities.antennaCount == count else {
            throw RigError.unsupportedOperation("Antenna capability does not match the mapped model")
        }
        return count
    }
}
