import Foundation

/// Explicit read-only EEPROM antenna layouts; no EEPROM writes are supported.
public enum YaesuPortableAntennaModel: Sendable {
    /// FT-817 band nibble layout, without 60m.
    case ft817
    /// FT-818 band nibble layout, including 60m.
    case ft818
}

extension YaesuPortableCAT: SupportsAntennaRouting {
    /// Antenna selection is read-only on these radios' CAT interface.
    /// - Parameter index: Requested antenna (always rejected without I/O).
    /// - Throws: `RigError.unsupportedOperation`.
    public func selectAntenna(_ index: Int) async throws {
        throw RigError.unsupportedOperation("FT-817/818 antenna selection is read-only; no EEPROM writes")
    }

    /// Antenna selection is read-only, regardless of receiver target.
    /// - Parameters:
    ///   - index: Requested antenna.
    ///   - vfo: Requested VFO.
    /// - Throws: `RigError.unsupportedOperation`, without I/O.
    public func selectAntenna(_ index: Int, vfo: VFO) async throws { try await selectAntenna(index) }

    /// Reads the current VFO's band-assigned front/rear antenna from EEPROM.
    /// - Returns: 1 for front, 2 for rear.
    /// - Throws: `RigError` for an unmapped model or incomplete status.
    public func getAntenna() async throws -> Int {
        try await withCATTransaction {
            try antennaModelGuard()
            let current = try await readAntennaEEPROM(0x55) & 1
            return try await portableAntennaInTransaction(vfo: current == 0 ? .a : .b).selected
        }
    }

    /// Reads the antenna for the band stored in VFO A/Main or B/Sub.
    /// This does not switch VFOs or write EEPROM.
    /// - Parameter vfo: Band register to inspect.
    /// - Returns: Selection; separate TX/RX routes remain unknown as in Hamlib.
    /// - Throws: `RigError` for unmapped models or incomplete EEPROM data.
    public func antennaRouting(vfo: VFO) async throws -> AntennaRouting {
        try await withCATTransaction { try await portableAntennaInTransaction(vfo: vfo) }
    }

    private func antennaModelGuard() throws {
        guard antennaModel != nil else { throw RigError.unsupportedOperation("No EEPROM antenna map for this portable model") }
    }

    private func portableAntennaInTransaction(vfo: VFO) async throws -> AntennaRouting {
        try antennaModelGuard()
        let bands = try await readAntennaEEPROM(0x59)
        let antennas = try await readAntennaEEPROM(0x7a)
        var band = Int((vfo == .a || vfo == .main) ? bands & 15 : bands >> 4)
        // Hamlib 49d0aeb ft817.c:1242: 817 lacks the 818's 60m nibble.
        if antennaModel == .ft817 && band >= 2 { band += 1 }
        guard band <= 15 else { throw RigError.invalidResponse }
        let bit = band < 10 ? 0 : band - 9
        let antenna = antennas & (1 << bit) == 0 ? 1 : 2
        return AntennaRouting(selected: antenna, transmit: nil, receive: nil)
    }

    private func readAntennaEEPROM(_ address: UInt8) async throws -> UInt8 {
        // ft817.c:704: 0x55 is a high-byte exception; other addresses use parity.
        try await writeCommandFrame(Data([0, address, 0, 0, 0xbb]))
        let bytes = try await transport.readExact(count: 2, timeout: 1.0)
        return bytes[address == 0x55 ? 0 : Int(address & 1)]
    }
}
