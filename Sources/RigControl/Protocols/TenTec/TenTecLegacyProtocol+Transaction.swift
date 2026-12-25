import Foundation

extension TenTecLegacyProtocol {
    // Acquire once at public/API bridge boundaries. Compound commands call
    // InTransaction helpers to retain ownership without recursive acquisition.
    func withCATTransaction<T: Sendable>(
        _ operation: () async throws -> T
    ) async throws -> T {
        await transactionGate.acquire()
        do {
            try CATTransactionGate.checkCancellation()
            let result = try await CATTransactionGate.runToCompletion(operation)
            await transactionGate.release()
            return result
        } catch {
            await transactionGate.release()
            throw error
        }
    }
}

// MARK: - Pre-write flush (Hamlib `tentec_transaction`)
//
// Hamlib's `tentec_transaction` discards unread input before every write
// (`rig_flush`, tentec.c:65 at ba5c3640c), and `tt550_transaction` does the
// same (tt550.c:78). Every Jupiter command goes through it (`tt538_transaction`,
// jupiter.c:253-286). On the RX-320 and Pegasus the setters write directly
// (`write_block`, no flush) and only the queries go through the transaction,
// so here only the non-Jupiter signal read flushes. A stale byte left by a
// timed-out reply would otherwise be read as the next reply. The flush is one
// `tcflush`; our writes drain (`tcdrain`) before returning, so no outgoing
// command is lost.

extension TenTecLegacyProtocol {

    /// Writes one command, discarding unread input first where Hamlib's
    /// transaction does: every Jupiter command, and `flushingInput` queries.
    func writeCommand(_ data: Data, flushingInput: Bool = false) async throws {
        if isJupiter || flushingInput {
            try await transport.flush()
        }
        try await transport.write(data)
    }
}
