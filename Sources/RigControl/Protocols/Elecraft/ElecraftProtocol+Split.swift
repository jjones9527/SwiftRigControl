import Foundation

extension ElecraftProtocol {
    // MARK: - Split Operation

    public func setSplit(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await setSplitInTransaction(enabled)
        }
    }

    func setSplitInTransaction(_ enabled: Bool) async throws {
        guard capabilities.hasSplit else {
            throw RigError.unsupportedOperation("Split operation not supported")
        }

        if model == .k4 {
            // Hamlib 8963b31 k4_set_split_vfo: FR cancels K4 split, so
            // change routing with FT alone and confirm the readback.
            try await setK4SplitInTransaction(enabled)
            return
        }

        if usesK3VerifiedWrites {
            // Hamlib e49e472 k3_set_split_vfo: FT1 / FR0, confirmed by FT.
            try await setK3SplitInTransaction(enabled)
            return
        }

        if enabled {
            // Split: RX on VFO A, TX on VFO B
            try await sendSetCommand("FR0")

            try await sendSetCommand("FT1")
        } else {
            // Normal: RX and TX on VFO A
            try await sendSetCommand("FR0")

            try await sendSetCommand("FT0")
        }
    }

    public func getSplit() async throws -> Bool {
        try await withCATTransaction {
            try await getSplitInTransaction()
        }
    }

    func getSplitInTransaction() async throws -> Bool {
        try await getSplitRoutingInTransaction().enabled
    }

    /// Reads the Elecraft transmit VFO from `FT` along with split state.
    ///
    /// The transmit selection is independent of the receive selection. Keeping
    /// it separate prevents receive-side rigctld queries from losing an active
    /// K3/K4 transmit VFO.
    ///
    /// - Returns: Whether split is enabled and the selected transmit VFO.
    public func getSplitRouting() async throws -> (enabled: Bool, txVFO: VFO) {
        try await withCATTransaction {
            try await getSplitRoutingInTransaction()
        }
    }

    func getSplitRoutingInTransaction() async throws -> (enabled: Bool, txVFO: VFO) {
        try await sendCommand("FT")
        let response = try await receiveResponse()

        // FT0; (TX on VFO A) or FT1; (TX on VFO B, split)
        let enabled = try Self.parseOnOffReply(response, command: "FT")
        return (enabled: enabled, txVFO: enabled ? .b : .a)
    }

    /// Sets the K4 split frequency and optional transmit mode as one
    /// transaction, matching the Hamlib K4 split-frequency path.
    ///
    /// VFO B is addressed before split is enabled because the K4 can recall
    /// a band-specific mode when its frequency changes. The current B mode
    /// is preserved when mode is nil; a requested mode is read back after
    /// writing and the final split state is verified.
    ///
    /// - Parameters:
    ///   - frequency: The transmit frequency in Hertz.
    ///   - mode: The transmit mode, or nil to preserve the current mode.
    /// - Throws: RigError.unsupportedOperation for non-K4 radios or when a
    ///   radio rejects or fails to verify a command.
    public func setK4SplitFrequencyMode(_ frequency: UInt64, mode: Mode?) async throws {
        try await withCATTransaction {
            try await setK4SplitFrequencyModeInTransaction(frequency, mode: mode)
        }
    }

    /// Prepares VFO B and enables split as one verified transaction on the
    /// K3, K3S or K4 (Hamlib `k3_set_split_freq_mode` / `k4_set_split_freq_mode`).
    ///
    /// VFO B's frequency is written first, because a band change can recall
    /// a stored mode, then its mode (if given), then split is enabled and
    /// confirmed. Incompatible modes or band recall can leave a K3 out of
    /// split; that is reported as an error rather than success.
    ///
    /// ```swift
    /// try await k3.setSplitFrequencyMode(14_076_000, mode: .dataUSB)
    /// ```
    /// - Parameters:
    ///   - frequency: The transmit frequency in Hertz.
    ///   - mode: The transmit mode, or nil to keep VFO B's mode.
    /// - Throws: `RigError.unsupportedOperation` on other Elecraft models, or
    ///   a command/verification error if the radio refuses a step.
    public func setSplitFrequencyMode(_ frequency: UInt64, mode: Mode?) async throws {
        try await withCATTransaction {
            switch model {
            case .k4:
                try await setK4SplitFrequencyModeInTransaction(frequency, mode: mode)
            case .k3, .k3S:
                try await setK3SplitFrequencyModeInTransaction(frequency, mode: mode)
            default:
                throw RigError.unsupportedOperation(
                    "Combined split frequency/mode is only supported by the K3, K3S and K4"
                )
            }
        }
    }

    func setK3SplitFrequencyModeInTransaction(_ frequency: UInt64, mode: Mode?) async throws {
        try await setFrequencyInTransaction(frequency, vfo: .b)
        if let mode {
            try await setModeInTransaction(mode, vfo: .b)
        }
        // Band recall and incompatible modes can both leave split off (e49e472).
        try await setK3SplitInTransaction(true)
    }

    func setK4SplitFrequencyModeInTransaction(_ frequency: UInt64, mode: Mode?) async throws {
        guard model == .k4 else {
            throw RigError.unsupportedOperation(
                "Combined split frequency/mode is only supported by the Elecraft K4"
            )
        }

        try await setFrequencyInTransaction(frequency, vfo: .b)
        if let mode {
            let current = try await getModeInTransaction(vfo: .b)
            if current != mode {
                try await setModeInTransaction(mode, vfo: .b)
                guard try await getModeInTransaction(vfo: .b) == mode else {
                    throw RigError.commandFailed("K4 rejected split transmit mode")
                }
            }
        }

        // setSplitInTransaction confirms FT1 on the K4 (8963b31).
        try await setSplitInTransaction(true)
    }

    /// Sets the K4 split (VFO B) mode without changing the split state,
    /// for rigctld `X` (Hamlib 5ea476381 `k4_set_split_mode`,
    /// k3.c:1726-1773@c615128f2).
    ///
    /// Reads `FT` first, writes the mode to VFO B (`MD$` / `DT$`), reads it
    /// back, then reads `FT` again: a K4 mode change can cancel split, and
    /// the observed state is put back with the verified `FT`-only write.
    /// Hamlib's `rig_set_split_mode` also skips the call while its cached
    /// PTT is on; we have no cached PTT, so we don't.
    ///
    /// - Throws: `RigError.commandFailed` when VFO B reads back another mode.
    func setK4SplitMode(_ mode: Mode) async throws {
        try await withCATTransaction {
            let initial = try await k4ReadValue("FT") == 1
            var failure: Error?
            do {
                try await setModeInTransaction(mode, vfo: .b)
                if try await getModeInTransaction(vfo: .b) != mode {
                    throw RigError.commandFailed("K4 rejected split transmit mode")
                }
            } catch {
                failure = error
            }
            // Restore split whether or not the mode took; the mode error
            // wins over a restore error, as in Hamlib.
            do {
                let observed = try await k4ReadValue("FT") == 1
                if observed != initial {
                    try await setK4SplitInTransaction(initial)
                }
            } catch {
                throw failure ?? error
            }
            if let failure { throw failure }
        }
    }

}
