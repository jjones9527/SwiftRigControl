import Foundation

// MARK: - Function toggles (Hamlib set_func, write-only)
//
// Hamlib 49d0aeb ft847_set_func: TONE `4A 00 00 00 0A` (encoder), TSQL
// `2A .. 0A` (encoder and decoder), off `8A .. 0A`. In satellite mode
// opcode_vfo moves the current VFO to SAT RX (`1A`). FT-847 writes are
// not acknowledged; has_get_func is RIG_FUNC_NONE.

extension YaesuFT847CAT: SupportsFunctions, WriteOnlyFunctions {

    nonisolated var writeOnlyFunctions: Set<RigFunction> { [.ctcssTone, .ctcssSquelch] }

    /// Sends the CTCSS encoder or encoder/decoder toggle.
    /// - Parameters:
    ///   - function: `.ctcssTone` or `.ctcssSquelch`.
    ///   - enabled: Whether to turn it on.
    /// - Throws: `RigError.unsupportedOperation` for other functions, or a
    ///   transport error.
    public func setFunction(_ function: RigFunction, enabled: Bool) async throws {
        let on: UInt8
        switch function {
        case .ctcssTone: on = 0x4A
        case .ctcssSquelch: on = 0x2A
        default: throw RigError.unsupportedOperation("\(function.rawValue) has no FT-847 CAT opcode")
        }
        try await withCATTransaction {
            let opcode: UInt8 = satelliteModeEnabled ? 0x1A : 0x0A
            try await transport.write(Data([enabled ? on : 0x8A, 0, 0, 0, opcode]))
        }
    }

    /// FT-847 CAT has no function readback (Hamlib has_get_func NONE).
    /// - Parameter function: The requested function.
    /// - Returns: Never returns.
    /// - Throws: `RigError.unsupportedOperation` without I/O.
    public func getFunction(_ function: RigFunction) async throws -> Bool {
        throw RigError.unsupportedOperation("FT-847 functions are write-only")
    }
}
