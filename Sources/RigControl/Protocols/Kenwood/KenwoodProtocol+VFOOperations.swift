import Foundation

// MARK: - VFO operations (v1.1 parity)
//
// Kenwood-text command map, cross-checked against Hamlib
// `rigs/kenwood/kenwood.c::kenwood_vfo_op` (lines 5724-5753):
//
//   "UP"    — step VFO up by configured tuning step
//   "DN"    — step VFO down
//   "BU"    — band up
//   "BD"    — band down
//   "VV"    — copy VFO A to B (RIG_OP_CPY)
//   "AC111" — start ATU tune cycle
//
// Hamlib's kenwood_vfo_op returns -RIG_EINVAL for everything else
// (kenwood.c:6385-6417). Earlier versions of this port also sent a bare
// "MC" and "MR" for memory clear / recall; those take a channel number on
// real radios (a bare MC is the read form), Hamlib has no such op, and
// they were removed. The remaining ops are sequences of FA/FB get/set, not
// compound commands, so they throw `.unsupportedOperation`.

extension KenwoodProtocol {

    public func performVFOOperation(_ op: VFOOperation) async throws {
        try await withCATTransaction {
            try await performVFOOperationInTransaction(op)
        }
    }

    func performVFOOperationInTransaction(_ op: VFOOperation) async throws {
        let command: String

        switch op {
        case .stepUp:
            command = "UP"
        case .stepDown:
            command = "DN"
        case .bandUp:
            command = "BU"
        case .bandDown:
            command = "BD"
        case .copyVFO:
            command = "VV"
        case .tune:
            command = "AC111"
        case .exchange, .toggle, .vfoToMemory, .memoryToVFO, .memoryClear:
            throw RigError.unsupportedOperation(
                "VFO operation '\(op.rawValue)' has no Kenwood text-protocol equivalent"
            )
        }

        // Kenwood set commands don't reply; sendSetCommand confirms
        // with ID; as Hamlib does.
        try await sendSetCommand(command)
    }
}
