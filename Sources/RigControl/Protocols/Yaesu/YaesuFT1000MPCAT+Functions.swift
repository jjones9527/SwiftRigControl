import Foundation

// MARK: - FT-920 tuner (Hamlib ft920_set_func / ft920_get_func)
//
// Hamlib 8fbfedd ft920.c:2397-2560 and ncmd ft920.c:369-371: TUNER 0 is
// bypass `00 00 00 00 81`, 1 is inline `00 00 00 01 81`, and 2 starts a
// tuning cycle `00 00 00 00 82`; no reply. The state comes from the
// status flags (`00 00 00 01 FA`, 8 bytes): byte 0 bit 2 tuning, byte 2
// bit 1 inline. We expose on/off (inline/bypass); on reads true while
// inline or tuning. The FT-1000MP family has no CAT tuner function here.

extension YaesuFT1000MPCAT: SupportsFunctions {

    /// Puts the FT-920 tuner inline (`true`) or in bypass (`false`).
    ///
    /// - Parameters:
    ///   - function: `.tuner`.
    ///   - enabled: Inline when `true`.
    /// - Throws: `RigError.unsupportedOperation` for other functions or
    ///   radios, or a transport error.
    public func setFunction(_ function: RigFunction, enabled: Bool) async throws {
        try requireFT920Tuner(function)
        try await withCATTransaction {
            try await transport.write(Data([0x00, 0x00, 0x00, enabled ? 0x01 : 0x00, 0x81]))
        }
    }

    /// Reads whether the FT-920 tuner is inline or tuning.
    ///
    /// - Parameter function: `.tuner`.
    /// - Returns: `true` when inline or tuning.
    /// - Throws: `RigError.unsupportedOperation` for other functions or
    ///   radios, or a transport error.
    public func getFunction(_ function: RigFunction) async throws -> Bool {
        try requireFT920Tuner(function)
        return try await withCATTransaction {
            let flags = try await readFlags()
            let base = flags.startIndex
            return flags[base] & 0x04 != 0 || flags[base + 2] & 0x02 != 0
        }
    }

    private func requireFT920Tuner(_ function: RigFunction) throws {
        guard family == .ft920, function == .tuner else {
            throw RigError.unsupportedOperation("\(function.rawValue) is not available on this radio over CAT")
        }
    }
}
