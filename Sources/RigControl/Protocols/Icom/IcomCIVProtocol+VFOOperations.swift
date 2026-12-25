import Foundation

// MARK: - VFO operations (v1.1 parity)
//
// CI-V command map, cross-checked against Hamlib `icom.c::icom_vfo_op`
// (rigs/icom/icom.c:8959-9054 at ba5c3640c) and `icom_defs.h`:
//
//   0x07 (C_SET_VFO) sub-commands:
//     0xA0 = S_BTOA      — VFO A=B (CPY on radios with A/B VFOs)
//     0xB1 = S_SUBTOMAIN — MAIN=SUB (CPY on Main/Sub-only radios)
//     0xB0 = S_XCHNG     — exchange A↔B
//     0xC0/C1/C2     — dual-watch on/off; not a VFO op for us
//
//   0x09 (C_WR_MEM)              — write VFO to current memory channel (FROM_VFO)
//   0x0A (C_MEM2VFO)             — recall current memory to VFO  (TO_VFO)
//   0x0B (C_CLR_MEM)             — clear current memory channel  (MCL)
//
//   0x1C (C_CTL_PTT) 0x01 (S_ANT_TUN) + 0x02 — start ATU tune (TUNE)
//
// Hamlib does not implement UP/DOWN/BAND_UP/BAND_DOWN/LEFT/RIGHT/
// TOGGLE for Icom (no CI-V wire equivalent). We follow suit —
// callers that need band navigation should set frequency directly.

extension IcomCIVProtocol {

    public func performVFOOperation(_ op: VFOOperation) async throws {
        try await withCATTransaction {
            try await performVFOOperationInTransaction(op)
        }
    }

    func performVFOOperationInTransaction(_ op: VFOOperation) async throws {
        let command: [UInt8]

        switch op {
        case .copyVFO:
            // Hamlib picks the sub-command from the radio's VFO list:
            // S_BTOA with A/B VFOs, S_SUBTOMAIN with Main/Sub only
            // (icom.c:8971-8990 at ba5c3640c). Through v1.3.1 we sent 07 A0 to all.
            command = [0x07, radioModel.hasMainSubVFOsOnly ? 0xB1 : 0xA0]
        case .exchange, .toggle:
            // Icom exposes only XCHG (0x07 0xB0); .toggle aliases
            // to XCHG since most user UIs treat them as the same
            // button. Radios that distinguish (none in our set)
            // would override. `.toggle` is not in any Icom capability set
            // (Hamlib's `icom_vfo_op` has no RIG_OP_TOGGLE case).
            //
            // `07 B0` swaps the contents; the selection stays, so
            // `currentVFO` is not flipped. Hamlib does the same: `rig_vfo_op`
            // only expires the cached VFO readback after XCHG / TOGGLE
            // (`rig.c:7826-7837`, `cache.c:1187-1198` at ba5c3640c) and
            // `icom_vfo_op` only resets the frequency/mode cache
            // (`icom.c:9033`); neither changes `current_vfo`. The next `v`
            // reads `07 D2` again on the models that have it.
            command = [0x07, 0xB0]
        case .vfoToMemory:
            command = [0x09]
        case .memoryToVFO:
            command = [0x0A]
        case .memoryClear:
            command = [0x0B]
        case .tune:
            // 0x1C 0x01 + data=0x02 (start tuning cycle)
            let frame = CIVFrame(to: civAddress, command: [0x1C, 0x01], data: [0x02])
            try await sendFrame(frame)
            let response = try await receiveFrame()
            guard response.isAck else {
                throw RigError.commandFailed("Radio rejected ATU tune")
            }
            return
        case .stepUp, .stepDown, .bandUp, .bandDown:
            throw RigError.unsupportedOperation(
                "VFO operation '\(op.rawValue)' has no Icom CI-V equivalent"
            )
        }

        let frame = CIVFrame(to: civAddress, command: command, data: [])
        try await sendFrame(frame)
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed(
                "Radio rejected VFO operation '\(op.rawValue)'"
            )
        }
    }
}

extension IcomRadioModel {
    /// The radio's VFOs are Main and Sub only, with no A/B pair: Hamlib's
    /// `vfo_list` has `RIG_VFO_MAIN | RIG_VFO_SUB` without `RIG_VFO_A |
    /// RIG_VFO_B` (ic756.c, ic7600.c, ic7610.c, ic7800.c, ic785x.c,
    /// ic7760.c:44). Selects MAIN=SUB (`07 B1`) for CPY.
    var hasMainSubVFOsOnly: Bool {
        switch self {
        case .ic756, .ic756pro, .ic756proII, .ic756proIII, .ic7600, .ic7610,
             .ic7760, .ic7800, .ic7850, .ic7851:
            return true
        default:
            return false
        }
    }
}
