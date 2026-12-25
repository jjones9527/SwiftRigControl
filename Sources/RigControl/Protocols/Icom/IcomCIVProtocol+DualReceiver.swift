import Foundation

/// Dual receiver radio extensions for Icom radios with Main/Sub architecture.
///
/// This extension provides Main/Sub band selection methods for dual-receiver radios.
/// Available for both 2-state (IC-7600) and 4-state (IC-9700) models.

// MARK: - Band Enum

/// Band selection for dual-receiver radios
public enum Band: String, Sendable {
    case main = "Main"
    case sub = "Sub"
}

// MARK: - Dual Receiver Protocol Extension

extension IcomCIVProtocol {

    // MARK: - Band Selection (Main/Sub)

    /// Select Main or Sub receiver band.
    ///
    /// Available for the dual-receiver radios IC-7600, IC-9700, IC-9100
    /// and IC-910H. On the IC-9100 and IC-910H this is the only way to
    /// reach the Sub band: their `selectVFO(.sub)` selects VFO B, as in
    /// Hamlib (see `IcomCIVProtocol+DualVFO.swift`).
    ///
    /// - Parameter band: The band to select (.main or .sub)
    /// - Throws: RigError if command fails
    ///
    /// ## Usage
    /// ```swift
    /// try await proto.selectBand(.main)  // Select Main receiver
    /// try await proto.selectBand(.sub)   // Select Sub receiver
    /// ```
    ///
    /// ## CI-V Command
    /// - Main: `FE FE [addr] E0 07 D0 FD`
    /// - Sub:  `FE FE [addr] E0 07 D1 FD`
    public func selectBand(_ band: Band) async throws {
        try await withCATTransaction {
            try await selectBandInTransaction(band)
            // An explicit selection is what later reads restore to
            // (IcomCIVProtocol+VFORestore). On the IC-9100 / IC-910H the
            // VFO cases name VFO A / B on the selected band, so a band
            // select leaves the remembered A / B alone (IcomCIVProtocol+DualVFO).
            if !Self.bandSeparateFromVFOModels.contains(radioModel) {
                currentVFO = band == .main ? .main : .sub
            }
        }
    }

    func selectBandInTransaction(_ band: Band) async throws {
        // Only available for Main/Sub radios (IC-7600, IC-9700, IC-9100, IC-910H)
        let dualReceiverModels: [IcomRadioModel] = [.ic7600, .ic9700, .ic9100, .ic910h]
        guard dualReceiverModels.contains(radioModel) else {
            throw RigError.unsupportedOperation("Band selection only available for dual-receiver radios")
        }

        let code: UInt8 = (band == .main) ? CIVFrame.VFOSelect.main : CIVFrame.VFOSelect.sub
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.selectVFO],
            data: [code]
        )

        try await sendFrame(frame)
        let response = try await receiveFrame()

        guard response.isAck else {
            throw RigError.commandFailed("Band selection rejected")
        }
    }

    /// Exchange Main and Sub receiver bands.
    ///
    /// Swaps the frequencies and settings between Main and Sub receivers.
    /// Available for all dual-receiver radios.
    ///
    /// - Throws: RigError if command fails
    ///
    /// ## Usage
    /// ```swift
    /// // Main: 14.200 MHz, Sub: 7.100 MHz
    /// try await proto.exchangeBands()
    /// // Main: 7.100 MHz, Sub: 14.200 MHz
    /// ```
    ///
    /// ## CI-V Command
    /// `FE FE [addr] E0 07 B0 FD`
    public func exchangeBands() async throws {
        try await withCATTransaction {
            try await exchangeBandsInTransaction()
        }
    }

    func exchangeBandsInTransaction() async throws {
        let dualReceiverModels: [IcomRadioModel] = [.ic7600, .ic9700, .ic9100]
        guard dualReceiverModels.contains(radioModel) else {
            throw RigError.unsupportedOperation("Band exchange only available for dual-receiver radios")
        }

        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.selectVFO],
            data: [CIVFrame.VFOSelect.exchangeBands]
        )

        try await sendFrame(frame)
        let response = try await receiveFrame()

        guard response.isAck else {
            throw RigError.commandFailed("Band exchange rejected")
        }
    }

    /// Enable or disable dualwatch mode.
    ///
    /// When enabled, radio monitors both Main and Sub receivers simultaneously.
    /// **Only available on IC-7600** - IC-9700/IC-9100 are true dual-receivers (both always active).
    ///
    /// - Parameter enabled: true to enable dualwatch, false to disable
    /// - Throws: RigError if command fails or radio doesn't support dualwatch
    ///
    /// ## Usage
    /// ```swift
    /// try await proto.setDualwatch(true)   // Enable simultaneous RX (IC-7600 only)
    /// try await proto.setDualwatch(false)  // Disable dualwatch (IC-7600 only)
    /// ```
    ///
    /// ## CI-V Command
    /// - ON:  `FE FE [addr] E0 07 C3 FD`
    /// - OFF: `FE FE [addr] E0 07 C2 FD`
    ///
    /// ## Note
    /// IC-9700 and IC-9100 are true dual-receiver radios where both receivers are
    /// always independent and active. Use the SUB AF/RF knob to turn Sub receiver on/off.
    public func setDualwatch(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await setDualwatchInTransaction(enabled)
        }
    }

    func setDualwatchInTransaction(_ enabled: Bool) async throws {
        // Only IC-7600 supports traditional dualwatch mode
        // IC-9700/IC-9100 are true dual-receivers (both always independent)
        let dualwatchModels: [IcomRadioModel] = [.ic7600]
        guard dualwatchModels.contains(radioModel) else {
            throw RigError.unsupportedOperation("Dualwatch mode only available on IC-7600. IC-9700/IC-9100 are true dual-receivers (both always active).")
        }

        let code: UInt8 = enabled ? CIVFrame.VFOSelect.dualwatchOn : CIVFrame.VFOSelect.dualwatchOff
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.selectVFO],
            data: [code]
        )

        try await sendFrame(frame)
        let response = try await receiveFrame()

        guard response.isAck else {
            throw RigError.commandFailed("Dualwatch command rejected")
        }
    }
}
