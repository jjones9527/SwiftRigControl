import Foundation

// MARK: - VFO toggle, as Hamlib's dummy rig
//
// Hamlib's dummy answers RIG_OP_TOGGLE by selecting the other VFO
// (`dummy_vfo_op`, `rigs/dummy/dummy.c:2212-2224` at ba5c3640c): VFO A
// selects B, VFO B selects A, and any other current VFO is -RIG_EVFO. It
// does not touch frequencies; RIG_OP_XCHG is the op that swaps
// (`dummy.c:2159-2176`). Through v1.6.0 the dummy treated `.toggle` like
// `.exchange` and swapped the frequencies.

extension DummyCATProtocol {

    /// The VFO `.toggle` selects when `current` is selected.
    ///
    /// - Parameter current: The current VFO.
    /// - Returns: `.b` for `.a`, `.a` for `.b`.
    /// - Throws: `RigError.invalidParameter` for any other VFO, where
    ///   Hamlib's dummy answers -RIG_EVFO.
    static func toggledVFO(from current: VFO) throws -> VFO {
        switch current {
        case .a: return .b
        case .b: return .a
        default:
            throw RigError.invalidParameter("TOGGLE needs VFO A or B selected, not \(current)")
        }
    }
}
