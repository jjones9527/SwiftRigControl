import Foundation

// MARK: - VFO operations (thf6a_vfo_op / thf7e_vfo_op)
//
// Hamlib thf6a.c:331 and thf7.c:325 implement only RIG_OP_UP ("UP") and
// RIG_OP_DOWN ("DW"); BAND_UP/BAND_DOWN are commented out as "Not
// implemented!" and everything else returns -RIG_EINVAL. The TH-F6A and
// TH-F7E advertise exactly UP | DOWN (THF6_VFO_OP, THF7_VFO_OP).
//
// Hamlib sends the command and reads one reply; the radio answers with the
// echoed command. Anything that is not an error reply ("?", "N", "E") is
// accepted, as with the other TH set commands in this actor.

extension THFamilyCAT: SupportsVFOOperations {

    public func performVFOOperation(_ op: VFOOperation) async throws {
        let command: String
        switch op {
        case .stepUp: command = "UP"
        case .stepDown: command = "DW"
        default:
            throw RigError.unsupportedOperation("VFO operation '\(op.rawValue)' is not supported on the TH-F family")
        }
        try await withCATTransaction {
            try await sendCommand(command)
            let reply = try await receiveResponse()
            guard !["?", "N", "E"].contains(reply) else {
                throw RigError.commandFailed("Radio rejected \(command)")
            }
        }
    }
}
