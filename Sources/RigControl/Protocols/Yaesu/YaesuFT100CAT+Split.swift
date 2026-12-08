import Foundation

// MARK: - Split (Hamlib ft100_set_split_vfo / ft100_get_split_vfo)
//
// Hamlib 8fbfedd ft100.c:1090-1133 and ncmd ft100.c:232-233: split on is
// `00 00 00 01 01`, off `00 00 00 00 01`, written without a reply. The
// state is flags byte 0 bit 0 (`00 00 00 01 FA`, 8 bytes).

extension YaesuFT100CAT: SupportsSplit {

    /// Turns split on or off.
    ///
    /// - Parameter enabled: Whether split is on.
    /// - Throws: A transport error.
    public func setSplit(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await transport.write(Data([0x00, 0x00, 0x00, enabled ? 0x01 : 0x00, 0x01]))
        }
    }

    /// Reads split from the flags block.
    ///
    /// - Returns: `true` if split is on.
    /// - Throws: A transport error or `RigError.timeout`.
    public func getSplit() async throws -> Bool {
        try await withCATTransaction {
            let flags = try await readBlock(opcodeFrame: [0x00, 0x00, 0x00, 0x01, 0xFA], length: Self.flagsLength)
            return flags[flags.startIndex] & 0x01 != 0
        }
    }
}
