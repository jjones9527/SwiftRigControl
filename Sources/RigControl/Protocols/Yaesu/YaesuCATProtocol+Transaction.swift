import Foundation

extension YaesuCATProtocol {
    // Public command entry points acquire the gate once. Nested operations
    // call their InTransaction helpers so VFO restoration stays in the same
    // transaction without reacquiring a gate already owned by this call.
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
