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

// IcomCIVProtocol: IcomCIVProtocol+SelectedVFORead.swift.
