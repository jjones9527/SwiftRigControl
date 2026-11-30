import Foundation

extension YaesuFT847CAT: SupportsDCD {
    /// Whether this bidirectional link can read RX status.
    public var supportsDCD: Bool { !isUnidirectional }

    /// Reads the RX-status carrier indication, independent of S-meter dots.
    /// - Parameter vfo: A/Main denotes the active receiver.
    /// - Returns: True when RX status bit 7 is clear.
    /// - Throws: Unsupported link/receiver or transport errors.
    public func getDCD(vfo: VFO) async throws -> Bool {
        try await withCATTransaction {
            guard supportsDCD, vfo == .a || vfo == .main else {
                throw RigError.unsupportedOperation("DCD requires bidirectional FT-847 active-receiver CAT")
            }
            // Hamlib ft847.c:1687-1710.
            let reply = try await sendStatusCommand(opcode: 0xE7, expectedLength: 1)
            return reply[0] & 0x80 == 0
        }
    }
}
