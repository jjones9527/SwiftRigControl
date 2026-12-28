import Foundation

extension ElecraftProtocol {
    // Acquire once at public/API bridge boundaries. Compound commands call
    // InTransaction helpers to retain ownership without recursive acquisition.
    func withCATTransaction<T: Sendable>(
        _ operation: () async throws -> T
    ) async throws -> T {
        await transactionGate.acquire()
        do {
            try CATTransactionGate.checkCancellation()
            // Not the K4, whose boundary recovery below flushes when needed
            // (`ElecraftProtocol+ReplyMatching.swift`).
            await discardStaleInputIfNeeded()
            let result = try await CATTransactionGate.runToCompletion {
                try await restoreCATBoundaryIfNeeded()
                return try await operation()
            }
            await transactionGate.release()
            return result
        } catch {
            if usesCATBoundaryRecovery, Self.errorLeavesBoundaryUncertain(error) {
                catBoundaryLost = true
            }
            await transactionGate.release()
            throw error
        }
    }
}
