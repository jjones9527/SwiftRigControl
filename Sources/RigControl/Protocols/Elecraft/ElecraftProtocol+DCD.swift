import Foundation

extension ElecraftProtocol: SupportsDCD {
    /// Reads whether a receiver's squelch is open.
    ///
    /// The K3 and K3S report it in the binary `IC` status, since `BY` times
    /// out on a K3 (Hamlib `k3_get_dcd`, `k3.c:1790-1830` at 814b01163,
    /// upstream 28189d1ab); that needs MCU 3.76 or later (`elecraft.c:611-615`)
    /// and reads the sub receiver too. The K2, KX2, KX3 and K4 use `BY`,
    /// which addresses the selected receiver only (`kenwood_get_dcd`).
    ///
    /// - Parameter vfo: `.a`/`.main`, or on the K3/K3S `.b`/`.sub` for the
    ///   sub receiver.
    /// - Returns: True when the squelch is open.
    /// - Throws: `RigError.unsupportedOperation` for a receiver or firmware
    ///   that can't report it, `RigError.invalidResponse` for a malformed
    ///   reply, or a transport error.
    public func getDCD(vfo: VFO) async throws -> Bool {
        try await withCATTransaction {
            if model == .k3 || model == .k3S {
                return try await k3SquelchOpen(sub: vfo == .b || vfo == .sub)
            }
            guard vfo == .a || vfo == .main else {
                throw RigError.unsupportedOperation("Elecraft BY addresses the selected receiver only")
            }
            // k2.c/k3.c register kenwood_get_dcd; its expected width is 3.
            try await sendCommand("BY")
            let reply = try await receiveResponse()
            switch reply {
            case "BY0": return false
            case "BY1": return true
            default: throw RigError.invalidResponse
            }
        }
    }

    /// `IC;` answers `IC` and five status bytes, each with its high bit
    /// set, then `;` (Elecraft K3 Programmer's Reference G5, Table 4). The
    /// bytes aren't text, so the reply is read raw (Hamlib exempts this one
    /// reply from its printable-text check, `kenwood.c:528-531`).
    private func k3SquelchOpen(sub: Bool) async throws -> Bool {
        guard try await mcuRevisionIsAtLeast(376) else {
            throw RigError.unsupportedOperation("IC reports squelch from K3 MCU 3.76")
        }
        try await sendCommand("IC")
        var status = Array(try await transport.readUntil(terminator: Self.terminator, timeout: responseTimeout))
        if status.last == Self.terminator { status.removeLast() }
        guard status.count == 7, status[0] == UInt8(ascii: "I"), status[1] == UInt8(ascii: "C"),
              status[2...6].allSatisfy({ $0 & 0x80 != 0 }) else {
            throw RigError.invalidResponse
        }
        // Byte a bit 6: BSET is on and the flags may be stale. Byte b bit 0:
        // the sub receiver is on.
        if status[2] & 0x40 != 0 || (sub && status[3] & 0x01 == 0) {
            throw RigError.unsupportedOperation("IC squelch status is not available now")
        }
        // Byte e: bit 4 main, bit 3 sub; set means the squelch is closed.
        return status[6] & (sub ? 0x08 : 0x10) == 0
    }
}
