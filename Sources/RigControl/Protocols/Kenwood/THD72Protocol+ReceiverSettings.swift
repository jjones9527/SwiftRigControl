extension THD72Protocol: SupportsReceiverSettings {
    private var receiverSettingsLayout: KenwoodFOLayout { family == .thd72 ? .thd72 : .thd74 }

    /// Receiver settings mapped to this model's packed FO record.
    public var readableReceiverSettings: Set<ReceiverSetting> { receiverSettingsLayout.settings }
    /// Writable receiver settings mapped to this model's packed FO record.
    public var writableReceiverSettings: Set<ReceiverSetting> { receiverSettingsLayout.settings }

    /// Reads one setting from a validated, explicitly addressed FO record.
    /// - Parameters:
    ///   - setting: Setting to query in its documented integer units.
    ///   - vfo: A/Main or B/Sub band selection.
    /// - Returns: Decoded setting; disabled handheld tones return zero.
    /// - Throws: Unsupported, malformed-response or transport errors.
    public func receiverSetting(_ setting: ReceiverSetting, vfo: VFO) async throws -> Int {
        try await withCATTransaction {
            let layout = receiverSettingsLayout
            guard layout.settings.contains(setting) else { throw RigError.unsupportedOperation(setting.rawValue) }
            let band = vfo == .b || vfo == .sub ? "1" : "0"
            try await sendCommand("FO \(band)")
            let fields = try layout.parse(try await receiveResponse(), vfo: vfo)
            return try layout.value(setting, fields: fields)
        }
    }

    /// Updates one packed setting while retaining every unrelated field.
    /// - Parameters:
    ///   - setting: Setting to update.
    ///   - value: Validated value; handheld tone/code zero disables that function.
    ///   - vfo: A/Main or B/Sub band selection.
    /// - Throws: Unsupported, invalid-value, malformed-response, rejection or transport errors.
    public func setReceiverSetting(_ setting: ReceiverSetting, value: Int, vfo: VFO) async throws {
        try await withCATTransaction {
            let layout = receiverSettingsLayout
            try layout.validate(setting, value: value)
            let band = vfo == .b || vfo == .sub ? "1" : "0"
            try await sendCommand("FO \(band)")
            let original = try layout.parse(try await receiveResponse(), vfo: vfo)
            let command = "FO " + layout.updating(setting, value: value, fields: original).joined(separator: ",")
            try await sendCommand(command)
            let reply = try await receiveResponse()
            guard reply == command else { throw RigError.commandFailed("FO update rejected or mismatched") }
        }
    }
}
