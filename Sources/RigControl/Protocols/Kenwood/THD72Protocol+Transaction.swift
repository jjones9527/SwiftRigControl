import Foundation

extension THD72Protocol: KenwoodReplyMatching {
    // Acquire once at public/API bridge boundaries. Compound commands call
    // InTransaction helpers to retain ownership without recursive acquisition.
    func withCATTransaction<T: Sendable>(
        _ operation: () async throws -> T
    ) async throws -> T {
        await transactionGate.acquire()
        do {
            try CATTransactionGate.checkCancellation()
            // thd72.c and thd74.c reach the radio through kenwood_transaction
            // for every CAT command (only the binary memory dump writes
            // directly), which flushes input before each write
            // (kenwood.c:400-401 at ba5c3640c). Once per operation, as in
            // KenwoodProtocol: it also drops buffered APRS / NMEA lines. A
            // reply still on its way is read past by `receiveResponse()`.
            // Errors ignored, as Hamlib ignores them; before connect the port
            // is closed.
            if await transport.isOpen { try? await transport.flush() }
            let result = try await CATTransactionGate.runToCompletion(operation)
            await transactionGate.release()
            return result
        } catch {
            await transactionGate.release()
            throw error
        }
    }
}
