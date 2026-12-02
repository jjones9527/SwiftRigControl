import Foundation

/// Busy-status layouts used by registered Kenwood-compatible models.
public enum KenwoodDCDProfile: Sendable, Equatable {
    /// BY followed by a single receiver status digit.
    case single
    /// BY followed by two digits, with only the first exposed as DCD.
    case mainOfTwo
    /// BY followed by main and sub receiver status digits.
    case dualReceiver
}

extension KenwoodProtocol: SupportsDCD {
    /// Whether this model has an explicitly mapped busy-status layout.
    public var supportsDCD: Bool { dcdProfile != nil }

    /// Reads the model-specific BY carrier/squelch indication.
    /// - Parameter vfo: Receiver A/Main, or B/Sub on dual-receiver profiles.
    /// - Returns: True when the requested receiver's status digit is 1.
    /// - Throws: Unsupported, malformed-response or transport errors.
    public func getDCD(vfo: VFO) async throws -> Bool {
        try await withCATTransaction {
            guard let profile = dcdProfile else {
                throw RigError.unsupportedOperation("DCD is not mapped for this Kenwood model")
            }
            let second = vfo == .b || vfo == .sub
            guard !second || profile == .dualReceiver else {
                throw RigError.unsupportedOperation("DCD cannot target receiver B on this model")
            }
            // Hamlib 49d0aeb kenwood.c:5846-5889, strict 0/1 fields.
            try await sendCommand("BY")
            let reply = try await receiveResponse()
            let digits = Array(reply.dropFirst(2))
            let width = profile == .single ? 1 : 2
            guard reply.hasPrefix("BY"), digits.count == width,
                  digits.allSatisfy({ $0 == "0" || $0 == "1" }) else {
                throw RigError.invalidResponse
            }
            return digits[second ? 1 : 0] == "1"
        }
    }
}
