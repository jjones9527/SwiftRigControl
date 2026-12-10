import Foundation
@testable import RigControl

/// The IC-9700 as found on the bench 2026-12-09 (USB CI-V and LAN), for use
/// as an ``EchoingCIVRadio`` responder.
///
/// UHF (444.100 MHz) is the selected band and the Sub band is VHF
/// (145.030 MHz), both D-STAR. `03` / `05`, `04` / `06` and `1A 06` act on the
/// CI-V operating band, which `07 D0` / `07 D1` move and which starts on Sub
/// (the radio answered `03` with 145.030 MHz); `07 00` / `07 01` pick the VFO
/// on that band. `25 nn` and `26 nn` act on the selected band's selected
/// (`00`) or unselected (`01`) VFO.
final class IC9700BandsModel: @unchecked Sendable {
    struct VFOState {
        var hz: UInt64
        var mode: UInt8 = CIVFrame.ModeCode.dstar
        var data: UInt8 = 0x00
        var filter: UInt8 = 0x01
    }

    private let lock = NSLock()
    private var main = [VFOState(hz: 444_100_000), VFOState(hz: 446_000_000)]  // [A, B]
    private var sub = [VFOState(hz: 145_030_000), VFOState(hz: 146_520_000)]
    private var mainVFO = 0, subVFO = 0
    private var pointerOnSub = true
    private var rejectsSelectedVFOCommands = false

    /// Satellite mode: the radio NAKs `25` and `26`.
    init(rejectsSelectedVFOCommands: Bool = false) {
        self.rejectsSelectedVFOCommands = rejectsSelectedVFOCommands
    }

    var mainSelected: VFOState { lock.withLock { main[mainVFO] } }
    var mainUnselected: VFOState { lock.withLock { main[1 - mainVFO] } }
    var subSelected: VFOState { lock.withLock { sub[subVFO] } }
    var mainSelectedHz: UInt64 { mainSelected.hz }
    var mainUnselectedHz: UInt64 { mainUnselected.hz }
    var subSelectedHz: UInt64 { subSelected.hz }

    private func withOperating<T>(_ body: (inout VFOState) -> T) -> T {
        if pointerOnSub { return body(&sub[subVFO]) }
        return body(&main[mainVFO])
    }

    func answer(_ body: [UInt8], _ radio: EchoingCIVRadio) -> [[UInt8]]? {
        lock.withLock {
            switch (body.first, body.count) {
            case (0x03, 1):
                let hz = withOperating { $0.hz }
                return [radio.reply([0x03] + BCDEncoding.encodeFrequency(hz))]
            case (0x05, 6):
                let hz = (try? BCDEncoding.decodeFrequency(Array(body.dropFirst()))) ?? 0
                withOperating { $0.hz = hz }
                return [radio.ack]
            case (0x04, 1):
                let state = withOperating { $0 }
                return [radio.reply([0x04, state.mode, state.filter])]
            case (0x06, 2), (0x06, 3):
                withOperating {
                    $0.mode = body[1]
                    if body.count == 3 { $0.filter = body[2] }
                }
                return [radio.ack]
            case (0x1A, 2) where body[1] == 0x06:
                let state = withOperating { $0 }
                return [radio.reply([0x1A, 0x06, state.data, state.filter])]
            case (0x1A, 4) where body[1] == 0x06:
                withOperating { $0.data = body[2] }
                return [radio.ack]
            case (0x07, 2):
                switch body[1] {
                case 0xD0: pointerOnSub = false
                case 0xD1: pointerOnSub = true
                case 0x00, 0x01:
                    if pointerOnSub { subVFO = Int(body[1]) } else { mainVFO = Int(body[1]) }
                default: return [radio.nak]
                }
                return [radio.ack]
            case (0x25, _) where rejectsSelectedVFOCommands,
                 (0x26, _) where rejectsSelectedVFOCommands:
                return [radio.nak]
            case (0x25, 2) where body[1] <= 1:
                let state = main[index(body[1])]
                return [radio.reply([0x25, body[1]] + BCDEncoding.encodeFrequency(state.hz))]
            case (0x25, 7) where body[1] <= 1:
                main[index(body[1])].hz = (try? BCDEncoding.decodeFrequency(Array(body.dropFirst(2)))) ?? 0
                return [radio.ack]
            case (0x26, 2) where body[1] <= 1:
                let state = main[index(body[1])]
                return [radio.reply([0x26, body[1], state.mode, state.data, state.filter])]
            case (0x26, 5) where body[1] <= 1:
                let i = index(body[1])
                main[i].mode = body[2]
                main[i].data = body[3]
                main[i].filter = body[4]
                return [radio.ack]
            default:
                return nil
            }
        }
    }

    private func index(_ number: UInt8) -> Int { number == 0 ? mainVFO : 1 - mainVFO }
}
