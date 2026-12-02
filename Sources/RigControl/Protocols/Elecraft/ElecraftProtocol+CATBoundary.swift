import Foundation

// MARK: - K4 CAT boundary recovery
//
// A K4 reply that arrives after its read timed out would otherwise be
// read as the answer to the next query. Hamlib `98700ea` ("track and
// recover K4 CAT exchanges", kenwood.c) keeps outstanding-ID accounting
// so later operations discard abandoned replies before sending; ambiguous
// framing fails closed. Upstream applies this to the K4 only; other
// Elecraft models keep their existing behaviour here as well.
//
// SwiftRigControl's equivalent: an interrupted K4 exchange marks the
// boundary lost; the next transaction flushes input, sends `ID;` and
// discards frames until the ID reply. If no ID reply arrives within the
// budget, the boundary stays lost and the operation throws.

extension ElecraftProtocol {

    /// Frames discarded while looking for the `ID` reply that re-opens
    /// the CAT stream after an interrupted exchange.
    static let boundaryRecoveryFrameBudget = 32

    /// Whether this model uses boundary recovery (K4 only, as upstream).
    var usesCATBoundaryRecovery: Bool { model == .k4 }

    /// Whether an error leaves a reply possibly in flight. Rejections
    /// (`?;`, `N;`) consume their own `ID;` reply in `sendSetCommand`, and
    /// unsupported/invalid-parameter errors happen before any I/O.
    static func errorLeavesBoundaryUncertain(_ error: any Error) -> Bool {
        if error is CancellationError { return true }
        guard let rigError = error as? RigError else { return true }
        switch rigError {
        case .timeout, .invalidResponse, .serialPortError:
            return true
        default:
            return false
        }
    }

    /// Re-establishes a known CAT boundary after an interrupted exchange.
    func restoreCATBoundaryIfNeeded() async throws {
        guard usesCATBoundaryRecovery, catBoundaryLost else { return }
        try await transport.flush()
        try await sendCommand("ID")
        for _ in 0..<Self.boundaryRecoveryFrameBudget {
            if try await receiveResponse().hasPrefix("ID") {
                catBoundaryLost = false
                return
            }
        }
        // Still unsynchronised: fail closed rather than guess.
        throw RigError.invalidResponse
    }
}
