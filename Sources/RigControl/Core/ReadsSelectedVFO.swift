import Foundation

/// A protocol that can read which VFO or receiver the radio has selected.
///
/// Hamlib's `rig_get_vfo` asks the backend when it implements `get_vfo`
/// and otherwise returns the VFO last set with `set_vfo` (rig.c). This
/// internal trait marks the backends that can answer; ``RigController``
/// falls back to its record of the last selection for the rest.
protocol ReadsSelectedVFO: CATProtocol {
    /// Reads the selected VFO from the radio.
    func selectedVFO() async throws -> VFO
}

extension KenwoodProtocol: ReadsSelectedVFO {
    /// `IF` (P13, the receive VFO) or TS-990 `CB` (Main/Sub), as Hamlib's
    /// `kenwood_get_vfo_if` / `ts990s_get_vfo`.
    func selectedVFO() async throws -> VFO {
        try await withCATTransaction { try await receiveVFO() }
    }
}

extension YaesuCATProtocol: ReadsSelectedVFO {
    /// `VS` where Hamlib's newcat table lists it (`newcat.c:595`);
    /// Main/Sub names on the dual-receiver FTDX-101 and FTX-1.
    func selectedVFO() async throws -> VFO {
        try await withCATTransaction {
            let vfo = try await receiveVFO()
            switch receiverSettingsModel {
            case .ftdx101d, .ftdx101mp, .ftx1: return vfo == .b ? .sub : .main
            default: return vfo
            }
        }
    }
}

extension TMFamilyCAT: ReadsSelectedVFO {}

// CI-V 07 D2 reports Main/Sub; Hamlib wires icom_get_vfo only on the
// IC-7600, IC-7610, IC-7760, IC-7800 and IC-785x (icom.c, 49d0aeb). It
// cannot report A/B, so other models fall back to the last selection.
extension IcomCIVProtocol: ReadsSelectedVFO {
    func selectedVFO() async throws -> VFO {
        guard [.ic7600, .ic7610, .ic7760, .ic7800, .ic7850, .ic7851].contains(radioModel) else {
            throw RigError.unsupportedOperation("CI-V receiver selection readback is unavailable")
        }
        return try await withCATTransaction {
            try await sendFrame(CIVFrame(to: civAddress, command: [0x07, 0xD2], data: []))
            let response = try await receiveFrame()
            if response.isNak { throw RigError.unsupportedOperation("CI-V receiver selection readback is unavailable") }
            guard response.command == [0x07], response.data.count == 2,
                  response.data[0] == 0xD2, response.data[1] <= 1 else { throw RigError.invalidResponse }
            // The reading becomes the VFO later selects restore to, as
            // `rig_get_vfo` stores it (`rig_observe_current_vfo`,
            // `rig.c:4306-4311`, Hamlib `ba5c3640c`).
            currentVFO = response.data[1] == 0 ? .main : .sub
            return currentVFO
        }
    }
}
