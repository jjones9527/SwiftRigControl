import Foundation

// MARK: - Split (transmit VFO) mode
//
// Hamlib icom_set_split_mode / icom_get_split_mode (icom.c), in order:
//
// 1. Radios with RIG_TARGETABLE_MODE address the other VFO directly with
//    `26` and selector 01 (the unselected VFO): IC-705, IC-7300/MK2,
//    IC-7610, IC-9700, IC-7760, IC-785x, IC-905.
// 2. Otherwise, radios with XCHG and without `no_xchg` swap VFOs
//    (`07 B0`), set or read the mode, and swap back.
// 3. Otherwise, select the TX VFO, set or read, and select RX again.
//
// The transmit VFO is the other VFO in split operation. The caller supplies
// the selected VFO; paths 2 and 3 restore it even when the mode command fails.

extension IcomCIVProtocol {

    /// Models Hamlib flags with RIG_TARGETABLE_MODE.
    static let hamlibTargetableModeModels: Set<IcomRadioModel> = [
        .ic705, .ic7300, .ic7300mk2, .ic7610, .ic9700, .ic7760, .ic7850, .ic7851, .ic905,
    ]

    /// These models address Main/Sub absolutely rather than selected/other.
    private static let absoluteModeModels: Set<IcomRadioModel> = [.ic7610, .ic7760, .ic7850, .ic7851]

    /// Models whose Hamlib priv caps set `no_xchg` (XCHG flickers or is absent).
    static let hamlibNoExchangeModels: Set<IcomRadioModel> = [
        .ic2730, .ic705, .ic7300, .ic7300mk2, .ic905, .ic910h, .ic9100, .ic9700, .icf8101,
        .id31, .id4100, .id51, .id5100, .id52Plus,
    ]

    /// Whether this radio has a safe way to address the split TX VFO's mode.
    var supportsSplitModeTargeting: Bool {
        Self.hamlibTargetableModeModels.contains(radioModel) || usesExchangeForSplitMode
            || (capabilities.requiresVFOSelection && commandSet.selectVFOCommand(.b) != nil)
    }

    var usesExchangeForSplitMode: Bool {
        capabilities.supportedVFOOperations.contains(.exchange)
            && !Self.hamlibNoExchangeModels.contains(radioModel)
    }

    /// Sets the split transmit VFO's mode without changing the operator's
    /// receive selection.
    ///
    /// ```swift
    /// try await ic7300.setSplitMode(.dataUSB)
    /// ```
    /// - Parameters:
    ///   - mode: The transmit mode.
    ///   - selectedVFO: The current receive selection, defaulting to A.
    /// - Throws: `RigError.unsupportedOperation` when the radio offers no
    ///   safe way to address the TX VFO, or a command error.
    public func setSplitMode(_ mode: Mode, selectedVFO: VFO = .a) async throws {
        try await setSplitMode(mode, passband: nil, selectedVFO: selectedVFO)
    }

    /// ``setSplitMode(_:selectedVFO:)`` with rigctld `X`'s passband: on the
    /// IC-9100 / IC-910H it picks the filter byte and `1A 03` width as `M`
    /// does (`IcomCIVProtocol+HamlibPassband.swift`); `nil` is the normal
    /// passband. Other radios ignore it.
    func setSplitMode(_ mode: Mode, passband: Int?, selectedVFO: VFO) async throws {
        try await withCATTransaction {
            if Self.hamlibTargetableModeModels.contains(radioModel) {
                let selector: UInt8 = Self.absoluteModeModels.contains(radioModel) && (selectedVFO == .b || selectedVFO == .sub) ? 0x00 : 0x01
                let frame = CIVFrame(to: civAddress, command: [CIVFrame.Command.targetableMode],
                                     data: [selector, try modeToIcomCode(mode), isDataMode(mode) ? 0x01 : 0x00,
                                            modeFilter(for: mode)])
                try await sendFrame(frame)
                guard try await receiveFrame().isAck else {
                    throw RigError.commandFailed("Radio rejected split mode \(mode)")
                }
                return
            }
            try await withTransmitVFOSelected(selectedVFO) {
                try await self.setModeInTransaction(mode, vfo: $0, selectingVFO: $1, passband: passband)
            }
        }
    }

    /// Reads the split transmit VFO's mode without changing the selection.
    /// - Parameter selectedVFO: The current receive selection, defaulting to A.
    /// - Returns: The transmit mode.
    /// - Throws: `RigError.unsupportedOperation` when the TX VFO cannot be
    ///   addressed, or a protocol error.
    public func getSplitMode(selectedVFO: VFO = .a) async throws -> Mode {
        try await withCATTransaction {
            if Self.hamlibTargetableModeModels.contains(radioModel) {
                let selector: UInt8 = Self.absoluteModeModels.contains(radioModel) && (selectedVFO == .b || selectedVFO == .sub) ? 0x00 : 0x01
                try await sendFrame(CIVFrame(to: civAddress, command: [CIVFrame.Command.targetableMode], data: [selector]))
                let response = try await receiveFrame()
                guard response.command == [CIVFrame.Command.targetableMode], response.data.count == 4,
                      response.data[0] == selector, response.data[2] <= 3,
                      (1...3).contains(response.data[3]) else { throw RigError.invalidResponse }
                return try icomCodeToMode(response.data[1], filter: response.data[3],
                                          isData: response.data[2] != 0)
            }
            return try await withTransmitVFOSelected(selectedVFO) {
                try await self.getModeInTransaction(vfo: $0, selectingVFO: $1)
            }
        }
    }

    /// Runs `body` with the TX VFO's settings reachable, then restores the
    /// original selection, also when `body` throws. `body` receives the
    /// VFO to address and whether it still has to select it: on the select
    /// path this helper has already selected it and restores `selectedVFO`
    /// itself, so `body` must not select-and-restore a second time
    /// (IcomCIVProtocol+VFORestore).
    private func withTransmitVFOSelected<T: Sendable>(
        _ selectedVFO: VFO, _ body: (VFO, Bool) async throws -> T
    ) async throws -> T {
        if usesExchangeForSplitMode {
            try await performVFOOperationInTransaction(.exchange)
            let result: T
            do {
                result = try await body(selectedVFO, true)
            } catch {
                try? await performVFOOperationInTransaction(.exchange)
                throw error
            }
            try await performVFOOperationInTransaction(.exchange)
            return result
        }
        // IC-9100 / IC-910H: `.b` / `.sub` are VFO B (`07 01`) on these
        // radios (IcomCIVProtocol+DualVFO), so with Main selected this is
        // `07 01` ... `07 00`, the VFO the split TX frequency goes to
        // (IcomCIVProtocol+SplitFrequency). Divergence from Hamlib, measured
        // at ba5c3640c against a CI-V fake
        // (Documentation/PARITY_STATUS_2026-12-24_wave3.md): rigctl `X`
        // turns split off before the backend call (`rig.c:5962`), so
        // `icom_set_split_mode` selects the receive VFO (`icom.c:6459`,
        // `07 00`) and writes the TX mode there; with Sub selected it then
        // fails (`RPRT -1`). We write the transmit VFO: `07 01` ... `07 00`
        // from Main, `07 00` ... `07 01` from Sub.
        guard capabilities.requiresVFOSelection, commandSet.selectVFOCommand(.b) != nil else {
            throw RigError.unsupportedOperation("Split mode is not safely targetable on this radio")
        }
        let target: VFO = (selectedVFO == .a || selectedVFO == .main) ? .b : .a
        try await selectVFOInTransaction(target)
        do {
            let result = try await body(target, false)
            try await selectVFOInTransaction(selectedVFO)
            return result
        } catch {
            try? await selectVFOInTransaction(selectedVFO)
            throw error
        }
    }
}
