import Foundation

extension YaesuPortableCAT: SupportsReceiverSettings {
    /// Portable binary CAT exposes no readback for these value commands.
    public var readableReceiverSettings: Set<ReceiverSetting> { [] }
    /// Verified write-only settings shared by FT-817/818 and FT-857/897.
    public var writableReceiverSettings: Set<ReceiverSetting> {
        [.repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch]
    }

    /// Rejects value readback because these CAT commands have no query form.
    /// - Parameters:
    ///   - setting: Requested setting.
    ///   - vfo: Requested receiver.
    /// - Returns: Never returns a value.
    /// - Throws: An unsupported-operation error without I/O.
    public func receiverSetting(_ setting: ReceiverSetting, vfo: VFO) async throws -> Int {
        throw RigError.unsupportedOperation("Portable CAT receiver settings are write-only")
    }

    /// Writes binary CAT settings and drains each frame's ACK byte.
    /// - Parameters:
    ///   - setting: Setting to update.
    ///   - value: Model-validated value; zero tone/code disables the function.
    ///   - vfo: A/Main denotes the active receiver; B/Sub cannot be targeted.
    /// - Throws: Unsupported, invalid-value or transport errors.
    public func setReceiverSetting(_ setting: ReceiverSetting, value: Int, vfo: VFO) async throws {
        try await withCATTransaction {
            guard vfo == .a || vfo == .main, writableReceiverSettings.contains(setting) else {
                throw RigError.unsupportedOperation("Portable setting cannot target this receiver")
            }
            // Hamlib ft817.c:1779-1925, ft857.c:1478-1620,
            // ft897.c:1368-1510. Each write has a one-byte ACK.
            var frames: [[UInt8]] = []
            switch setting {
            case .repeaterShift:
                guard (-1...1).contains(value) else { throw RigError.invalidParameter("Invalid repeater direction") }
                frames = [[value == 0 ? 0x89 : value < 0 ? 0x09 : 0x49, 0, 0, 0, 0x09]]
            case .repeaterOffset:
                guard value >= 0, value % 10 == 0, value <= 999_999_990 else { throw RigError.invalidParameter("Offset must fit exact 10 Hz BCD units") }
                frames = [YaesuBinaryFrame.encodeBCDBigEndian8(UInt64(value / 10)) + [0xF9]]
            case .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch:
                if value == 0 { frames = [[0x8A, 0, 0, 0, 0x0A]]; break }
                let dcs = setting == .dcsCode || setting == .dcsSquelch
                let tones = YaesuReceiverSettingsProfile.models[.ft2000]!.tones
                guard (dcs ? KenwoodFOLayout.codes : tones).contains(value) else { throw RigError.invalidParameter("Unsupported portable tone/code") }
                let bytes = Array(YaesuBinaryFrame.encodeBCDBigEndian8(UInt64(value)).suffix(2))
                frames = [bytes + bytes + [dcs ? 0x0C : 0x0B]]
                let enable: UInt8?
                switch setting {
                case .ctcssTone: enable = 0x4A
                case .ctcssSquelch: enable = 0x2A
                case .dcsSquelch: enable = 0x0A
                default: enable = dcsCodeEnablesEncoder ? 0x0C : nil
                }
                if let enable { frames.append([enable, 0, 0, 0, 0x0A]) }
            default: throw RigError.unsupportedOperation("No portable tuning-step query/set mapping")
            }
            for frame in frames {
                try await writeCommandFrame(Data(frame))
                _ = try await readAckByte()
            }
        }
    }
}
