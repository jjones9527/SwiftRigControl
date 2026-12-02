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

        try await setSplitInTransaction(true)
        guard try await getSplitInTransaction() else {
            throw RigError.commandFailed("K4 did not enable split")
        }
    }


}
