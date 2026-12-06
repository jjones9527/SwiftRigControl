import Foundation

// MARK: - Function toggles (Hamlib set_func, write-only)
//
// Hamlib 49d0aeb ft817_set_func (ft817.c:1718), ft857_set_func and
// ft897_set_func send one opcode per toggle and read its ACK byte:
// LOCK `00 00 00 00 00` / `.. 80`, TONE `4A .. 0A` (CTCSS encoder),
// TSQL `2A .. 0A` (encoder and decoder), off `8A .. 0A`. has_get_func is
// RIG_FUNC_NONE, so there is no readback.

extension YaesuPortableCAT: SupportsFunctions, WriteOnlyFunctions {

    nonisolated var writeOnlyFunctions: Set<RigFunction> { [.lock, .ctcssTone, .ctcssSquelch, .dcsSquelch] }

    /// Sends the binary CAT opcode for a lock or tone toggle.
    /// - Parameters:
    ///   - function: `.lock`, `.ctcssTone` or `.ctcssSquelch`.
    ///   - enabled: Whether to turn it on.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   transport error.
    public func setFunction(_ function: RigFunction, enabled: Bool) async throws {
        let frame: [UInt8]
        switch function {
        case .lock: frame = [0, 0, 0, 0, enabled ? 0x00 : 0x80]
        case .ctcssTone: frame = [enabled ? 0x4A : 0x8A, 0, 0, 0, 0x0A]
        case .ctcssSquelch: frame = [enabled ? 0x2A : 0x8A, 0, 0, 0, 0x0A]
        case .dcsSquelch: frame = [enabled ? 0x0A : 0x8A, 0, 0, 0, 0x0A]
        default: throw RigError.unsupportedOperation("\(function.rawValue) has no portable CAT opcode")
        }
        try await withCATTransaction {
            try await writeCommandFrame(Data(frame))
            _ = try await readAckByte()
        }
    }

    /// Portable CAT has no function readback (Hamlib has_get_func NONE).
    /// - Parameter function: The requested function.
    /// - Returns: Never returns.
    /// - Throws: `RigError.unsupportedOperation` without I/O.
    public func getFunction(_ function: RigFunction) async throws -> Bool {
        throw RigError.unsupportedOperation("Portable CAT functions are write-only")
    }
}
