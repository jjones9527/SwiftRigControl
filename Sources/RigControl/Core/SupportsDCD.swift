import Foundation

/// Radios that can report a receiver's carrier/squelch-open indicator.
///
/// DCD is a Boolean receive-status indication, independent of signal strength
/// and transmit/PTT state. It does not measure signal quality or decode audio.
public protocol SupportsDCD: CATProtocol {
    /// Whether the current model/link has a verified DCD query mapping.
    var supportsDCD: Bool { get async }
    /// Reads the selected receiver's DCD indication.
    /// - Parameter vfo: Receiver or band to query.
    /// - Returns: True when the receiver reports carrier/squelch open.
    /// - Throws: A transport, unsupported-operation or invalid-response error.
    func getDCD(vfo: VFO) async throws -> Bool
}

public extension SupportsDCD {
    /// Opt-in implementations support DCD unless their model/link restricts it.
    var supportsDCD: Bool { true }
}
