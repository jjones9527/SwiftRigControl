import Foundation

// MARK: - VFO operations (tmd710_vfo_op)
//
// Hamlib tmd710.c:2445 implements only RIG_OP_UP ("UP") and RIG_OP_DOWN
// ("DW") and reads the reply into an ack buffer; every other op returns
// -RIG_EINVAL. TMD710_VFO_OP is UP | DOWN for both the TM-D710 and TM-V71.
// The radio echoes the command, which `sendEchoedCommand` consumes and checks.

extension TMFamilyCAT: SupportsVFOOperations {

    public func performVFOOperation(_ op: VFOOperation) async throws {
        let command: String
        switch op {
        case .stepUp: command = "UP"
        case .stepDown: command = "DW"
        default:
            throw RigError.unsupportedOperation("VFO operation '\(op.rawValue)' is not supported on the TM family")
        }
        try await withCATTransaction {
            try await sendEchoedCommand(command)
        }
    }
}
