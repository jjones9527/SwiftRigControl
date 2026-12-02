extension TenTecLegacyProtocol: SupportsReceiverSettings {
    /// Pegasus has a local software tuning increment, with no CAT query.
    public var readableReceiverSettings: Set<ReceiverSetting> { supportsLocalTuningStep ? [.tuningStep] : [] }
    /// Pegasus's tuning increment is stored locally, matching Hamlib TT-550.
    public var writableReceiverSettings: Set<ReceiverSetting> { readableReceiverSettings }

    /// Reads the local Pegasus software increment without radio I/O.
    /// - Parameters:
    ///   - setting: Must be tuningStep on Pegasus.
    ///   - vfo: A/Main; the increment is global to this adapter.
    /// - Returns: The local increment in Hz, initially 100.
    /// - Throws: Unsupported model, setting or receiver.
    public func receiverSetting(_ setting: ReceiverSetting, vfo: VFO) async throws -> Int {
        guard readableReceiverSettings.contains(setting), vfo == .a || vfo == .main else {
            throw RigError.unsupportedOperation("No local tuning increment on this model/receiver")
        }
        return localTuningStep
    }

    /// Stores the Pegasus software increment without changing radio state.
    /// - Parameters:
    ///   - setting: Must be tuningStep on Pegasus.
    ///   - value: Positive increment in Hz.
    ///   - vfo: A/Main; the increment is global to this adapter.
    /// - Throws: Unsupported model/setting/receiver or invalid increment.
    public func setReceiverSetting(_ setting: ReceiverSetting, value: Int, vfo: VFO) async throws {
        guard writableReceiverSettings.contains(setting), vfo == .a || vfo == .main else {
            throw RigError.unsupportedOperation("No local tuning increment on this model/receiver")
        }
        guard value > 0 else { throw RigError.invalidParameter("Tuning increment must be positive") }
        // Hamlib 49d0aeb tt550.c:1533-1567 stores this in priv->stepsize.
        localTuningStep = value
    }
}
