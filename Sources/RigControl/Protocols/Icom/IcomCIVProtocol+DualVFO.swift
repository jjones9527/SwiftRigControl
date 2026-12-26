import Foundation

/// Dual VFO extensions for Icom radios with 4-state VFO model.
///
/// This extension provides VFO A/B selection methods for dual-receiver radios
/// where EACH receiver (Main and Sub) has its own VFO A and VFO B.
///
/// ## Supported Radios
/// - IC-9700 (VHF/UHF/1.2GHz with satellite mode)
/// - IC-9100 (HF/VHF/UHF with satellite mode)
/// - IC-910H (VHF/UHF with satellite mode)
///
/// ## 4-State VFO Model
/// ```
/// Radio
/// ├── Main Receiver (0xD0)
/// │   ├── VFO A (0x00)
/// │   └── VFO B (0x01)
/// └── Sub Receiver (0xD1)
///     ├── VFO A (0x00)
///     └── VFO B (0x01)
/// ```
///
/// ## Usage
/// ```swift
/// // Select Main receiver, VFO A
/// try await proto.selectBand(.main)
/// try await proto.selectVFO(.a)
///
/// // Or use composite method
/// try await proto.selectBandVFO(band: .main, vfo: .a)
/// ```

// MARK: - IC-9100 / IC-910H: VFO cases are VFO A / B
//
// Hamlib names the VFOs of the IC-9100 and IC-910H as VFO A / B, not as the
// Main / Sub bands. Their VFO lists hold A, B, Main and Sub (`ic9100.c:34`,
// `ic910.c:89`), so `vfo_fixup` maps Main to VFO A and Sub to VFO B
// (`misc.c:2252-2292` at Hamlib `ba5c3640c`, called from `rig_set_vfo`,
// `rig.c:4136`), and `ic9700_set_vfo`, which both borrow (`ic9100.c:256`,
// `ic910.c:328`), sends `07 00` / `07 01` (`ic9700.c:578-593`). Measured
// with rigctl against `simic9100` / `simic910` (2026-12-25): `V Main` and
// `V VFOA` send `07 00`; `V Sub` and `V VFOB` send `07 01`; `V SubA` sends
// `07 D1`, `07 00`; `V MainB` sends `07 D0`, `07 01`.
//
// Here: the command sets are `.currentOnly` (`StandardIcomCommandSet.ic9100`
// / `.ic910H`), so `selectVFO`, every select-operate-restore
// (IcomCIVProtocol+VFORestore) and the bridge's `V` send `07 00` for `.a` /
// `.main` and `07 01` for `.b` / `.sub`, on whichever band is selected. The
// bands stay reachable as in Hamlib's `V MainA` / `V SubB`:
// `selectBandVFO(band:vfo:)` sends the same `07 D0` / `07 D1` then
// `07 00` / `07 01`, and `selectBand(_:)` sends the band select alone.
// ``currentVFO`` holds the A / B last selected: `selectBandVFO` sets it to
// `vfo`; `selectBand` leaves it, since the radio keeps each band's own A / B
// and this library cannot read which one that is (`07 D2` is not registered
// for these models).
//
// Through v1.6.0 these radios were `.mainSub` and `.main` / `.sub` sent
// `07 D0` / `07 D1`; `selectBandVFO(band: .sub, vfo: .a)` sent `07 D1`
// then `07 D0`, so it never reached Sub's VFO A.
//
// In satellite mode the IC-9100 (and, since 2026-12-26, the IC-9700) selects
// `07 D0` / `07 D1` for A / Main and B / Sub, as Hamlib does
// (IcomCIVProtocol+SatelliteMode). The IC-910H keeps
// `07 00` / `07 01`: Hamlib never caches its satellite mode.

// MARK: - Dual VFO Protocol Extension

extension IcomCIVProtocol {

    /// Models whose VFO cases select VFO A / B on the selected band, with
    /// the band selected separately (see the note above).
    static let bandSeparateFromVFOModels: Set<IcomRadioModel> = [.ic9100, .ic910h]

    // MARK: - Composite VFO Selection (Band + VFO)

    /// Select both band (Main/Sub) and VFO (A/B) in one operation.
    ///
    /// **Only available for 4-state radios (IC-9700, IC-9100, IC-910H).**
    ///
    /// This is a composite method that selects both the receiver band and the VFO,
    /// providing explicit 4-state selection (Main-A, Main-B, Sub-A, Sub-B).
    ///
    /// - Parameters:
    ///   - band: The receiver band to select (.main or .sub)
    ///   - vfo: The VFO to select (.a or .b)
    /// - Throws: RigError if radio doesn't support 4-state VFO or command fails
    ///
    /// ## Usage
    /// ```swift
    /// try await proto.selectBandVFO(band: .main, vfo: .a)  // Main-A
    /// try await proto.selectBandVFO(band: .main, vfo: .b)  // Main-B
    /// try await proto.selectBandVFO(band: .sub, vfo: .a)   // Sub-A
    /// try await proto.selectBandVFO(band: .sub, vfo: .b)   // Sub-B
    /// ```
    public func selectBandVFO(band: Band, vfo: VFO) async throws {
        try await withCATTransaction {
            try await selectBandVFOInTransaction(band: band, vfo: vfo)
            // What later reads restore to (IcomCIVProtocol+VFORestore). One
            // `currentVFO` cannot hold Sub *and* its A/B, so on the IC-9700
            // Sub keeps the band; on Main, `.a` / `.b` already imply the
            // Main band. On the IC-9100 / IC-910H the VFO cases never cross
            // bands, so the A / B is what is restored.
            if Self.bandSeparateFromVFOModels.contains(radioModel) {
                currentVFO = vfo
            } else {
                currentVFO = band == .sub ? .sub : vfo
            }
        }
    }

    func selectBandVFOInTransaction(band: Band, vfo: VFO) async throws {
        let dualVFOModels: [IcomRadioModel] = [.ic9700, .ic9100, .ic910h]
        guard dualVFOModels.contains(radioModel) else {
            throw RigError.unsupportedOperation(
                "4-state VFO selection only available on IC-9700, IC-9100, IC-910H"
            )
        }
        // In satellite mode the IC-9100 has no A / B per band
        // (IcomCIVProtocol+SatelliteMode).
        if routesVFOsToBands {
            throw RigError.invalidParameter("No VFO A / B per band in satellite mode")
        }

        // Select band first
        try await selectBandInTransaction(band)

        // Then select VFO on that band
        try await selectVFOInTransaction(vfo)
    }

    /// Equalize VFO A and VFO B on the currently selected receiver.
    ///
    /// **Only available for 4-state radios (IC-9700, IC-9100).**
    ///
    /// Copies the frequency and settings from VFO A to VFO B (or vice versa)
    /// on the currently active receiver (Main or Sub).
    ///
    /// - Throws: RigError if radio doesn't support this operation or command fails
    ///
    /// ## Usage
    /// ```swift
    /// try await proto.selectBand(.main)  // Select Main receiver
    /// try await proto.equalizeVFOs()     // Copy Main-A → Main-B
    ///
    /// try await proto.selectBand(.sub)   // Select Sub receiver
    /// try await proto.equalizeVFOs()     // Copy Sub-A → Sub-B
    /// ```
    ///
    /// ## CI-V Command
    /// `FE FE [addr] E0 07 A0 FD`
    public func equalizeVFOs() async throws {
        try await withCATTransaction {
            try await equalizeVFOsInTransaction()
        }
    }

    func equalizeVFOsInTransaction() async throws {
        let dualVFOModels: [IcomRadioModel] = [.ic9700, .ic9100]
        guard dualVFOModels.contains(radioModel) else {
            throw RigError.unsupportedOperation(
                "VFO equalization per receiver only available on 4-state radios (IC-9700, IC-9100)"
            )
        }

        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.selectVFO],
            data: [CIVFrame.VFOSelect.equalizeBands]  // This is actually 0xA0, works for VFO A/B too
        )

        try await sendFrame(frame)
        let response = try await receiveFrame()

        guard response.isAck else {
            throw RigError.commandFailed("VFO equalization rejected")
        }
    }
}

// MARK: - Convenience Methods

extension IcomCIVProtocol {
    /// Get human-readable description of current VFO state for 4-state radios.
    ///
    /// This is a helper method for debugging and logging.
    ///
    /// - Parameters:
    ///   - band: Current band (.main or .sub)
    ///   - vfo: Current VFO (.a or .b)
    /// - Returns: Formatted string like "Main-A" or "Sub-B"
    public func vfoStateDescription(band: Band, vfo: VFO) -> String {
        return "\(band.rawValue)-\(vfo.rawValue)"
    }
}
