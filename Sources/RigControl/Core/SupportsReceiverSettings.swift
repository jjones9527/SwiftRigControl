/// Common receiver settings with integer units matching rigctld.
public enum ReceiverSetting: String, CaseIterable, Sendable, Hashable {
    /// Tuning increment in Hz, using the model's exact supported table.
    /// Zero selects automatic stepping only on models that explicitly support it.
    case tuningStep = "ts"
    /// Duplex direction: -1 for minus, 0 for simplex, 1 for plus.
    case repeaterShift = "rptr_shift"
    /// Unsigned repeater offset magnitude in Hz.
    case repeaterOffset = "rptr_offs"
    /// Transmit CTCSS frequency in tenths of Hz (885 means 88.5 Hz).
    case ctcssTone = "ctcss_tone"
    /// Receive CTCSS frequency in tenths of Hz. Enable handling is model-specific;
    /// handhelds may report zero when disabled and enable the function on write.
    case ctcssSquelch = "ctcss_sql"
    /// Transmit DCS code as decimal digits (23 means code 023).
    /// Setting a CI-V code uses normal TX/RX polarity, matching Hamlib.
    case dcsCode = "dcs_code"
    /// Receive DCS code as decimal digits. Some models use zero to disable DCS.
    case dcsSquelch = "dcs_sql"

    var fieldLabel: String {
        switch self {
        case .tuningStep: "Tuning Step"
        case .repeaterShift: "Repeater Shift"
        case .repeaterOffset: "Repeater Offset"
        case .ctcssTone: "CTCSS Tone"
        case .ctcssSquelch: "CTCSS Squelch"
        case .dcsCode: "DCS Code"
        case .dcsSquelch: "DCS Squelch"
        }
    }
}

/// Direction of repeater duplex operation, separate from offset magnitude.
public enum RepeaterShift: Int, Sendable, CaseIterable {
    /// Transmit below the receive frequency.
    case minus = -1
    /// Use the same transmit and receive frequency.
    case simplex = 0
    /// Transmit above the receive frequency.
    case plus = 1
}

/// An adapter with individually mapped read and write receiver settings.
public protocol SupportsReceiverSettings: CATProtocol {
    /// Settings with a verified query mapping for this model.
    var readableReceiverSettings: Set<ReceiverSetting> { get async }
    /// Settings with a verified write mapping for this model.
    var writableReceiverSettings: Set<ReceiverSetting> { get async }
    /// Queries an uncached setting using the integer units in `ReceiverSetting`.
    /// - Parameters:
    ///   - setting: Setting to query.
    ///   - vfo: Receiver or band to address.
    /// - Returns: The decoded setting in its documented units.
    /// - Throws: Unsupported, malformed-response or transport errors.
    func receiverSetting(_ setting: ReceiverSetting, vfo: VFO) async throws -> Int
    /// Writes a setting after validating its model-specific allowed values.
    /// - Parameters:
    ///   - setting: Setting to write.
    ///   - value: Integer value in the setting's documented units.
    ///   - vfo: Receiver or band to address.
    /// - Throws: Unsupported, invalid-parameter, rejection or transport errors.
    func setReceiverSetting(_ setting: ReceiverSetting, value: Int, vfo: VFO) async throws
}
