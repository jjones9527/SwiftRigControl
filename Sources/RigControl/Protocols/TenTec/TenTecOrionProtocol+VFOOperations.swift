import Foundation

// MARK: - VFO operations (tt565_vfo_op)
//
// Hamlib orion.c:1953 builds these ASCII set commands (no reply is read):
//
//   RIG_OP_UP / RIG_OP_DOWN   "*AS+1\r" / "*AS-1\r"   (A or B = current VFO)
//   RIG_OP_TUNE               "*TTT\r"   (Hamlib: "MAY BE BROKEN")
//
// TT565_VFO_OPS (orion.h:148) also lists TO_VFO and FROM_VFO, which send
// "*KR<vfo><ch>" / "*KW<vfo><ch>" with the channel `rig_set_mem` stored
// (`tt565_set_mem`, orion.c:1916; see `TenTecOrionProtocol+MemorySelection`).
// The Eagle (TT599_VFO_OPS) advertises only those two.

extension TenTecOrionProtocol: SupportsVFOOperations {

    public func performVFOOperation(_ op: VFOOperation) async throws {
        let payload: [UInt8]
        let vfoChar: UInt8 = currentVFO == .b ? 0x42 : 0x41  // 'B' / 'A'
        switch op {
        case .stepUp: payload = [vfoChar, 0x53, 0x2B, 0x31]    // "AS+1"
        case .stepDown: payload = [vfoChar, 0x53, 0x2D, 0x31]  // "AS-1"
        case .tune: payload = Array("TTT".utf8)
        case .memoryToVFO, .vfoToMemory:
            // `*K<R|W><vfo><ch>`, the channel as `%d` (orion.c:1963).
            payload = Array("K\(op == .memoryToVFO ? "R" : "W")\(currentVFO == .b ? "B" : "A")\(memoryChannel)".utf8)
        default:
            throw RigError.unsupportedOperation("VFO operation '\(op.rawValue)' is not available on \(radioModel.rawValue)")
        }
        try await withCATTransaction {
            try await sendSet(payload)
        }
    }
}
