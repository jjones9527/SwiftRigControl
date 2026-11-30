import Foundation

extension YaesuFT847CAT: SupportsReceiverSettings {
    /// FT-847 CAT value commands have no documented query form.
    public var readableReceiverSettings: Set<ReceiverSetting> { [] }
    /// Mapped write-only settings; offset writes require a bidirectional link.
    public var writableReceiverSettings: Set<ReceiverSetting> {
        var settings: Set<ReceiverSetting> = [.ctcssTone, .ctcssSquelch, .dcsSquelch, .repeaterShift]
        if !isUnidirectional { settings.insert(.repeaterOffset) }
        return settings
    }

    /// Rejects readback of write-only FT-847 setting commands.
    /// - Parameters:
    ///   - setting: Requested setting.
    ///   - vfo: Requested receiver.
    /// - Returns: Never returns a value.
    /// - Throws: Unsupported without I/O.
    public func receiverSetting(_ setting: ReceiverSetting, vfo: VFO) async throws -> Int {
        throw RigError.unsupportedOperation("FT-847 receiver settings are write-only")
    }

    /// Writes the FT-847-specific tone code, DCS or repeater command.
    /// - Parameters:
    ///   - setting: Setting to update.
    ///   - value: Validated value in the setting's integer units.
    ///   - vfo: Main, or SAT RX/TX tone routing when satellite mode is enabled.
    /// - Throws: Unsupported receiver/link, invalid-value or transport errors.
    public func setReceiverSetting(_ setting: ReceiverSetting, value: Int, vfo: VFO) async throws {
        try await withCATTransaction {
            guard writableReceiverSettings.contains(setting) else { throw RigError.unsupportedOperation(setting.rawValue) }
            let second = vfo == .b || vfo == .sub
            let tone = setting == .ctcssTone || setting == .ctcssSquelch || setting == .dcsSquelch
            guard !second || tone && satelliteModeEnabled else { throw RigError.unsupportedOperation("FT-847 setting cannot target this receiver") }
            let opcodeOffset: UInt8 = satelliteModeEnabled ? (second ? 0x20 : 0x10) : 0
            let frame: [UInt8]
            // Hamlib 49d0aeb ft847.c:1884-2000: tone values are a table
            // of CAT codes, unlike the portable radios' BCD frequencies.
            switch setting {
            case .ctcssTone, .ctcssSquelch:
                let tones = YaesuLegacyToneTable.ctcss
                let codes: [UInt8] = [0x3F,0x39,0x1F,0x3E,0x0F,0x3D,0x1E,0x3C,0x0E,0x3B,
                    0x1D,0x3A,0x0D,0x1C,0x0C,0x1B,0x0B,0x1A,0x0A,0x19,0x09,0x18,0x08,
                    0x17,0x07,0x16,0x06,0x15,0x05,0x14,0x04,0x13,0x03,0x12,0x02,0x11,0x01,0x10,0x00]
                guard let index = tones.firstIndex(of: value), codes.indices.contains(index) else { throw RigError.invalidParameter("Unsupported FT-847 CTCSS tone") }
                frame = [codes[index], 0, 0, 0, 0x0B + opcodeOffset]
            case .dcsSquelch:
                guard KenwoodFOLayout.codes.contains(value) else { throw RigError.invalidParameter("Unsupported DCS code") }
                frame = Array(YaesuBinaryFrame.encodeBCDBigEndian8(UInt64(value)).suffix(2)) + [0,0,0x0C + opcodeOffset]
            case .repeaterShift:
                guard (-1...1).contains(value) else { throw RigError.invalidParameter("Invalid repeater shift") }
                frame = [0,0,0,0,value == 0 ? 0x89 : value < 0 ? 0x09 : 0x49]
            case .repeaterOffset:
                guard value >= 0, value % 10 == 0, value <= 999_999_990 else { throw RigError.invalidParameter("Offset must fit exact 10 Hz BCD units") }
                frame = YaesuBinaryFrame.encodeBCDBigEndian8(UInt64(value / 10)) + [0xF9]
            default: throw RigError.unsupportedOperation(setting.rawValue)
            }
            // FT-847 sets do not acknowledge; awaiting a byte would consume
            // a later status response. This also preserves UNI behavior.
            try await transport.write(Data(frame))
        }
    }
}
