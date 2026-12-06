import Foundation

// MARK: - VFO operations (tt565_vfo_op)
//
// Hamlib orion.c:1953 builds these ASCII set commands (no reply is read):
//
//   RIG_OP_UP / RIG_OP_DOWN   "*AS+1\r" / "*AS-1\r"   (A or B = current VFO)
//   RIG_OP_TUNE               "*TTT\r"   (Hamlib: "MAY BE BROKEN")
//
// TT565_VFO_OPS (orion.h:148) also lists TO_VFO and FROM_VFO, which send
// "*KR<vfo><ch>" / "*KW<vfo><ch>" with a channel that only `rig_set_mem`
// supplies (`tt565_set_mem` stores it, orion.c:1916). This port has no
// set_mem/get_mem yet, so those two are not exposed; the Eagle (TT599_VFO_OPS
// is TO_VFO | FROM_VFO only) therefore advertises none.

extension TenTecOrionProtocol: SupportsVFOOperations {

    public func performVFOOperation(_ op: VFOOperation) async throws {
        let payload: [UInt8]
        let vfoChar: UInt8 = currentVFO == .b ? 0x42 : 0x41  // 'B' / 'A'
        switch op {
        case .stepUp: payload = [vfoChar, 0x53, 0x2B, 0x31]    // "AS+1"
        case .stepDown: payload = [vfoChar, 0x53, 0x2D, 0x31]  // "AS-1"
        case .tune: payload = Array("TTT".utf8)
        default:
            throw RigError.unsupportedOperation("VFO operation '\(op.rawValue)' is not available on \(radioModel.rawValue)")
        }
        try await withCATTransaction {
            try await sendSet(payload)
        }
    }
}
