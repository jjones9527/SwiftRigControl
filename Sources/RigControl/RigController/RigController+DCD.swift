import Foundation

extension RigController {
    /// Whether this radio's protocol implements a DCD receive-status query.
    public var supportsDCD: Bool {
        get async {
            guard let receiver = proto as? any SupportsDCD else { return false }
            return await receiver.supportsDCD
        }
    }

    /// Reads the receiver's carrier/squelch-open indication without caching.
    ///
    /// This indication is distinct from signal strength and PTT. For the
    /// TH-D72 family, A/Main selects band A and B/Sub selects band B.
    ///
    /// - Parameter vfo: Receiver or band to query (defaults to A).
    /// - Returns: True when the receiver reports carrier/squelch open.
    /// - Throws: `RigError.notConnected`, `RigError.unsupportedOperation`,
    ///   or the underlying protocol/transport error.
    ///
    /// ```swift
    /// let active = try await rig.dcd(vfo: .b)
    /// ```
    public func dcd(vfo: VFO = .a) async throws -> Bool {
        guard connected else { throw RigError.notConnected }
        guard let receiver = proto as? any SupportsDCD, await receiver.supportsDCD else {
            throw RigError.unsupportedOperation("DCD receive status is not implemented for this radio")
        }
        return try await receiver.getDCD(vfo: vfo)
    }
}
