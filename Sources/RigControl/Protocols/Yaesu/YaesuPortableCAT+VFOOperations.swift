import Foundation

// MARK: - VFO operations (ft817_vfo_op / ft857_vfo_op / ft897_vfo_op)
//
// Hamlib declares `.vfo_ops = RIG_OP_TOGGLE` and nothing else for the FT-817,
// FT-818, FT-857, FT-857D, FT-897 and FT-897D (ft817.c:1973, ft857.c:1650,
// ft897.c:1199). TOGGLE is the `toggle vfo a/b` opcode `00 00 00 00 81`; the
// radio answers with one ACK byte. Hamlib's FT-817 backend waits 100 ms
// afterwards because the radio needs time to switch, and the FT-897 backend
// treats a rejected (-RIG_ERJCTED) reply as success; we only wait.
// Every other operation returns -RIG_EINVAL there, so it is unsupported here.

extension YaesuPortableCAT: SupportsVFOOperations {

    /// Performs a VFO operation.
    /// - Parameter op: Only `.toggle` (swap the displayed VFO A/B) exists.
    /// - Throws: `RigError.unsupportedOperation` for other operations, or a
    ///   transport error.
    public func performVFOOperation(_ op: VFOOperation) async throws {
        guard op == .toggle else {
            throw RigError.unsupportedOperation("\(op.rawValue) is not available on portable Yaesu CAT")
        }
        try await withCATTransaction {
            try await writeCommandFrame(Data([0, 0, 0, 0, 0x81]))
            _ = try await readAckByte()
            noteVFOToggled()
        }
        try await CATTransactionGate.pause(nanoseconds: 100_000_000)
    }
}
