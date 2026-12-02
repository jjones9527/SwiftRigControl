import Foundation

extension YaesuPortableCAT: SupportsDCD {
    /// Reads the active receiver's carrier indication (RX status bit 7).
    /// - Parameter vfo: A/Main denotes the currently selected receive VFO.
    /// - Returns: True when RX status bit 7 is clear; tone-match bit 6 is separate.
    /// - Throws: Unsupported receiver or transport errors.
    public func getDCD(vfo: VFO) async throws -> Bool {
        try await withCATTransaction {
            guard vfo == .a || vfo == .main else {
                throw RigError.unsupportedOperation("Portable CAT DCD cannot select VFO B")
            }
            // Hamlib ft817.c:1213-1240; do not confuse tone-match with carrier.
            let reply = try await sendStatusCommand(opcode: 0xE7, expectedLength: 1)
            return reply[0] & 0x80 == 0
        }
    }
}
