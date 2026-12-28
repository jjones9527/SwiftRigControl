import Foundation

extension KenwoodProtocol {
    // Acquire once at public/API bridge boundaries. Compound commands call
    // InTransaction helpers to retain ownership without recursive acquisition.
    func withCATTransaction<T: Sendable>(
        _ operation: () async throws -> T
    ) async throws -> T {
        await transactionGate.acquire()
        do {
            try CATTransactionGate.checkCancellation()
            await discardStaleInput()
            let result = try await CATTransactionGate.runToCompletion(operation)
            await transactionGate.release()
            return result
        } catch {
            await transactionGate.release()
            throw error
        }
    }

    /// Discards input left on the port before an operation writes.
    ///
    /// A reply that arrives after its command timed out (a busy radio, or a
    /// Mac too loaded to read it in time) would otherwise be read as the reply
    /// to the next command: a stale `FA` as the current frequency, or an `ID`
    /// as an answer to `FA`. Hamlib flushes before every command it writes
    /// (`rig_flush` in `kenwood_transaction`, kenwood.c:400-401 at ba5c3640c)
    /// but not before the `ID;` that verifies a set (kenwood.c:459-460).
    /// Within one operation our reads already skip or reject replies they do
    /// not expect, and some write two commands before reading (`RM` then
    /// `ID` for the TX meters), so the flush is once per operation. Before
    /// connect the port is closed; ``connectInTransaction()`` flushes after
    /// opening it. Flush errors are ignored, as Hamlib ignores them.
    private func discardStaleInput() async {
        guard await transport.isOpen else { return }
        try? await transport.flush()
    }
}
