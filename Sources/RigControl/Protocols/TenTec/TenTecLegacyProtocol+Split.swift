import Foundation

// MARK: - Jupiter split (Hamlib tt538_set_split_vfo / tt538_get_split_vfo)
//
// Hamlib 8fbfedd jupiter.c:484-515: `*O1` turns split on and `*O0` off, with
// no reply; `?O` answers `O0` or `O1` and a CR. The TX VFO is always B
// while split is on. The other legacy Ten-Tecs have no CAT split.

extension TenTecLegacyProtocol: SupportsSplit {

    /// Turns Jupiter split on (`*O1`) or off (`*O0`).
    ///
    /// - Parameter enabled: Whether split is on.
    /// - Throws: `RigError.unsupportedOperation` on radios other than the
    ///   Jupiter, or a transport error.
    public func setSplit(_ enabled: Bool) async throws {
        guard isJupiter else { throw RigError.unsupportedOperation("Split is not available on this Ten-Tec") }
        try await withCATTransaction {
            try await transport.write(Data([0x2A, 0x4F, enabled ? 0x31 : 0x30, Self.cr]))
        }
    }

    /// Reads Jupiter split (`?O`).
    ///
    /// - Returns: `true` if split is on.
    /// - Throws: `RigError.unsupportedOperation` on radios other than the
    ///   Jupiter, `RigError.invalidResponse` for a malformed reply, or a
    ///   transport error.
    public func getSplit() async throws -> Bool {
        guard isJupiter else { throw RigError.unsupportedOperation("Split is not available on this Ten-Tec") }
        return try await withCATTransaction {
            try await transport.write(Data([0x3F, 0x4F, Self.cr]))
            let reply = [UInt8](try await transport.readExact(count: 3, timeout: responseTimeout))
            // Hamlib treats any second byte other than '0' as on; we accept
            // only the two documented values.
            guard reply.count == 3, reply[0] == 0x4F, reply[2] == Self.cr,
                  reply[1] == 0x30 || reply[1] == 0x31 else { throw RigError.invalidResponse }
            return reply[1] == 0x31
        }
    }
}
