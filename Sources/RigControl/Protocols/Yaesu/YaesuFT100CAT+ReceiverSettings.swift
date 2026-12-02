import Foundation

extension YaesuFT100CAT: SupportsReceiverSettings {
    /// Mapped fields in the FT-100 32-byte status block.
    public var readableReceiverSettings: Set<ReceiverSetting> { [.repeaterShift, .dcsCode, .ctcssTone] }
    /// Mapped FT-100 repeater direction and DCS value setters.
    public var writableReceiverSettings: Set<ReceiverSetting> { readableReceiverSettings }

    /// Reads the receiver's repeater direction or DCS code.
    /// - Parameters:
    ///   - setting: Repeater shift or DCS code.
    ///   - vfo: A/Main denotes the active receiver.
    /// - Returns: Decoded direction or DCS decimal digits.
    /// - Throws: Unsupported, malformed-response or transport errors.
    public func receiverSetting(_ setting: ReceiverSetting, vfo: VFO) async throws -> Int {
        try await withCATTransaction {
            try validateSettingReceiver(setting, vfo: vfo)
            // Hamlib 49d0aeb ft100.c:94-111,1168-1247.
            let status = try await readBlock(opcodeFrame: [0,0,0,0,0x10], length: Self.statusLength)
            if setting == .repeaterShift {
                let flags = status[status.startIndex + 8]
                return flags & 0x04 != 0 ? -1 : flags & 0x08 != 0 ? 1 : 0
            }
            let values = setting == .ctcssTone ? YaesuLegacyToneTable.ctcss : KenwoodFOLayout.codes
            let index = Int(status[status.startIndex + (setting == .ctcssTone ? 6 : 7)])
            guard values.indices.contains(index) else { throw RigError.invalidResponse }
            return values[index]
        }
    }

    /// Writes the FT-100 opcode/parameter format without changing enable flags.
    /// - Parameters:
    ///   - setting: Repeater shift or DCS code.
    ///   - value: Validated direction or allowed code.
    ///   - vfo: A/Main denotes the active receiver.
    /// - Throws: Unsupported, invalid-value or transport errors.
    public func setReceiverSetting(_ setting: ReceiverSetting, value: Int, vfo: VFO) async throws {
        try await withCATTransaction {
            try validateSettingReceiver(setting, vfo: vfo)
            let parameter: UInt8
            if setting == .repeaterShift {
                guard (-1...1).contains(value) else { throw RigError.invalidParameter("Invalid repeater shift") }
                parameter = value == 0 ? 0 : value < 0 ? 1 : 2
            } else {
                let values = setting == .ctcssTone ? YaesuLegacyToneTable.ctcss : KenwoodFOLayout.codes
                guard let index = values.firstIndex(of: value) else { throw RigError.invalidParameter("Unsupported FT-100 tone/code") }
                parameter = UInt8(index)
            }
            try await transport.write(Data([0,0,0,parameter,setting == .repeaterShift ? 0x84 : setting == .ctcssTone ? 0x90 : 0x91]))
        }
    }

    private func validateSettingReceiver(_ setting: ReceiverSetting, vfo: VFO) throws {
        guard readableReceiverSettings.contains(setting), vfo == .a || vfo == .main else {
            throw RigError.unsupportedOperation("Unmapped FT-100 setting/receiver")
        }
        // CTCSS uses the manufacturer's 39-entry table, rather than the
        // duplicated entries in Hamlib's legacy FT-100 table.
    }
}
