extension RigController {
    /// Settings that can be queried on the configured radio.
    public var readableReceiverSettings: Set<ReceiverSetting> {
        get async { await (proto as? any SupportsReceiverSettings)?.readableReceiverSettings ?? [] }
    }

    /// Settings that can be written on the configured radio.
    public var writableReceiverSettings: Set<ReceiverSetting> {
        get async { await (proto as? any SupportsReceiverSettings)?.writableReceiverSettings ?? [] }
    }

    /// Queries a receiver setting without caching.
    ///
    /// ```swift
    /// let stepHz = try await rig.receiverSetting(.tuningStep)
    /// let toneHz = Double(try await rig.receiverSetting(.ctcssTone)) / 10
    /// ```
    /// - Parameters:
    ///   - setting: Setting and units to query.
    ///   - vfo: Receiver or band (defaults to A).
    /// - Returns: Value in the integer units documented by `ReceiverSetting`.
    /// - Throws: Not-connected, unsupported or underlying protocol errors.
    public func receiverSetting(_ setting: ReceiverSetting, vfo: VFO = .a) async throws -> Int {
        guard connected else { throw RigError.notConnected }
        guard let adapter = proto as? any SupportsReceiverSettings,
              await adapter.readableReceiverSettings.contains(setting) else {
            throw RigError.unsupportedOperation("No read mapping for \(setting.rawValue)")
        }
        return try await adapter.receiverSetting(setting, vfo: vfo)
    }

    /// Writes a validated setting with model-specific tone-enable behavior.
    ///
    /// CI-V and FTX-1 value commands preserve enable state. Kenwood handhelds
    /// and other Yaesu newcat models may enable the selected tone function;
    /// zero disables it where the model explicitly supports that value.
    ///
    /// ```swift
    /// try await rig.setReceiverSetting(.tuningStep, value: 5000)
    /// try await rig.setReceiverSetting(.ctcssTone, value: 885)
    /// ```
    /// - Parameters:
    ///   - setting: Setting to write.
    ///   - value: Value in the integer units documented by `ReceiverSetting`.
    ///   - vfo: Receiver or band (defaults to A).
    /// - Throws: Not-connected, unsupported, invalid-value or protocol errors.
    public func setReceiverSetting(_ setting: ReceiverSetting, value: Int, vfo: VFO = .a) async throws {
        guard connected else { throw RigError.notConnected }
        guard let adapter = proto as? any SupportsReceiverSettings,
              await adapter.writableReceiverSettings.contains(setting) else {
            throw RigError.unsupportedOperation("No write mapping for \(setting.rawValue)")
        }
        try await adapter.setReceiverSetting(setting, value: value, vfo: vfo)
    }

    /// Reads the duplex direction independently of offset magnitude.
    /// - Parameter vfo: Receiver or band (defaults to A).
    /// - Returns: Minus, simplex or plus.
    /// - Throws: Not-connected, unsupported or malformed-response errors.
    public func repeaterShift(vfo: VFO = .a) async throws -> RepeaterShift {
        guard let shift = RepeaterShift(rawValue: try await receiverSetting(.repeaterShift, vfo: vfo)) else {
            throw RigError.invalidResponse
        }
        return shift
    }

    /// Sets duplex direction independently of offset magnitude.
    /// - Parameters:
    ///   - shift: Minus, simplex or plus.
    ///   - vfo: Receiver or band (defaults to A).
    /// - Throws: Not-connected, unsupported or protocol errors.
    public func setRepeaterShift(_ shift: RepeaterShift, vfo: VFO = .a) async throws {
        try await setReceiverSetting(.repeaterShift, value: shift.rawValue, vfo: vfo)
    }
}
