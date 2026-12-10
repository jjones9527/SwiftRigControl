import Foundation

extension IcomCIVProtocol {
    // Acquire once at public/API bridge boundaries. Compound commands call
    // InTransaction helpers to retain ownership without recursive acquisition.
    // Async-state decoding and cache callbacks never acquire the wire gate.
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
