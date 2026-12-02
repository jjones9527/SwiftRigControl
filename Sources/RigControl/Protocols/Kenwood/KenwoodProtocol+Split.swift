import Foundation

extension KenwoodProtocol {
    // MARK: - Split Operation

    /// Enables or disables the model's default split operation.
    ///
    /// TS-990 selects Main receive before enabling Sub transmit; disabling
    /// it preserves the receive selection. Verified FR/FT models select A receive
    /// before setting B transmit (on) or A transmit (off). TS-570 split off
    /// ends after receive selection. TS-940 uses its SP split toggle.
    /// Unmapped profiles retain
    /// their legacy FT path pending a model-specific routing audit.
    ///
    /// - Note: On FR/FT profiles, disabling split always returns receive and
    ///   transmit to VFO A (`FR0` then `FT0`), even if the operator was
    ///   receiving on B. This deliberately differs from Hamlib's
    ///   `kenwood_set_split_vfo`, which sends `FR<current>;FT0` and so can
    ///   leave RX B / TX A, which is still a split.
    /// - Parameter enabled: Whether split should be enabled.
    /// - Throws: Unsupported, command-rejection or transport errors.
    public func setSplit(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await setSplitInTransaction(enabled)
        }
    }

    func setSplitInTransaction(_ enabled: Bool) async throws {
        guard capabilities.hasSplit else {
            throw RigError.unsupportedOperation("Split operation not supported")
        }

        if splitProfile == .sp {
            // Hamlib 49d0aeb ts940.c:178 registers kenwood_set_split;
            // kenwood.c:2270-2300 toggles split with SP, not FT.
            try await sendSetCommand(enabled ? "SP1" : "SP0")
            return
        }

        if splitProfile == .ts990 {
            // Hamlib kenwood_set_split_vfo: TS-990 permits Main RX/Sub TX.
            // Select Main before TB1; disabling split must preserve selection.
            if enabled { try await selectReceiveVFO(.main) }
            try await sendSetCommand(enabled ? "TB1" : "TB0")
            return
        }

        // Hamlib 49d0aeb kenwood.c:2107-2195 selects FR before FT;
        // FR itself can clear split, so FT must be sent last. Apply this
        // only to verified profiles, independently of meter formats.
        switch splitProfile {
        case .frFT, .ts480, .ts890:
            try await selectReceiveVFO(.a)
        case .ts570:
            // ts570.c:571-674: an explicit FR selects RX and clears split.
            // Split off needs no FT; split on applies FT only after FR.
            try await selectReceiveVFO(.a)
            if !enabled { return }
        default: break
        }
        let command = enabled ? "FT1" : "FT0"
        try await sendSetCommand(command)
    }

    /// Reads split state through the model's authoritative status path.
    ///
    /// TS-890 TB can report split even when FT selects memory, which the
    /// current VFO type cannot represent in ``getSplitRouting()``.
    /// TS-570 compares FR/FT and also supports Boolean memory-state reads.
    /// TS-480 reads IF's split flag without querying FT in memory RX mode.
    public func getSplit() async throws -> Bool {
        try await withCATTransaction {
            try await getSplitInTransaction()
        }
    }

    func getSplitInTransaction() async throws -> Bool {
        if splitProfile == .ts890 { return try await splitStatusTB() }
        if splitProfile == .ts570 { return try await ts570SplitStatus().enabled }
        if splitProfile == .ts480 { return try await ts480SplitFlag() }
        // FT selects the transmitter, not the split flag. Use IF[32] or
        // the model's dedicated TB status even when receive B is active.
        return try await getSplitRoutingInTransaction().enabled
    }

    /// Reads split state and the transmit VFO using the radio's status data.
    ///
    /// Hamlib derives this from `IF` for ordinary Kenwood radios; TS-890S
    /// uses FT/TB, while TS-570 and TS-480 use explicit FR/FT selectors.
    /// The TS-990S reports its split state with `TB` and only
    /// supports Main receive / Sub transmit split operation. TS-890S memory
    /// transmit routing is unsupported by the current VFO value type.
    public func getSplitRouting() async throws -> (enabled: Bool, txVFO: VFO) {
        try await withCATTransaction {
            try await getSplitRoutingInTransaction()
        }
    }

    func getSplitRoutingInTransaction() async throws -> (enabled: Bool, txVFO: VFO) {
        if splitProfile == .ts480 { return try await ts480SplitRouting() }
        if splitProfile == .ts570 {
            let status = try await ts570SplitStatus()
            switch status.transmitCode {
            case "0": return (status.enabled, .a)
            case "1": return (status.enabled, .b)
            default: throw RigError.unsupportedOperation("Memory transmit routing is not represented by the VFO API")
            }
        }
        if splitProfile == .ts890 {
            // Hamlib 49d0aeb ts890s.c:474-513 uses FT for TX, TB for split.
            try await sendCommand("FT")
            let selector = try await receiveResponse()
            guard selector.count == 3, selector.hasPrefix("FT") else {
                throw RigError.invalidResponse
            }
            let transmit: VFO
            switch selector.last {
            case "0": transmit = .a
            case "1": transmit = .b
            case "3": throw RigError.unsupportedOperation("Memory transmit routing is not represented by the VFO API")
            default: throw RigError.invalidResponse
            }
            return (try await splitStatusTB(), transmit)
        }

        if splitProfile == .ts990 {
            // ts990s.c:770-800: TB alone determines the fixed TX route.
            // CB selects the operating receiver, not the transmit route.
            let enabled = try await splitStatusTB()
            return (enabled, enabled ? .sub : .main)
        }

        try await sendCommand("IF")
        let response = try await receiveResponse()
        let chars = Array(response)
        guard chars.count > 32, chars[0] == "I", chars[1] == "F" else {
            throw RigError.invalidResponse
        }
        guard chars[28] == "0" || chars[28] == "1" else {
            throw RigError.invalidResponse
        }

        let receive: VFO
        switch chars[30] {
        case "0": receive = .a
        case "1": receive = .b
        default: throw RigError.invalidResponse
        }

        let enabled: Bool
        switch chars[32] {
        case "0": enabled = false
        case "1": enabled = true
        default: throw RigError.invalidResponse
        }

        // Hamlib's IF interpretation reports the receive VFO while split is
        // off, and VFO B as the normal split transmitter. During transmit,
        // IF reports the active transmit side, so preserve that detail.
        let transmitting = chars[28] == "1"
        let txVFO = enabled ? (transmitting ? receive : .b) : receive
        return (enabled, txVFO)
    }

    private func splitStatusTB() async throws -> Bool {
        // ts890s.c:506-509 and ts990s.c:770-800 use TB for split state.
        try await sendCommand("TB")
        let status = try await receiveResponse()
        guard status == "TB0" || status == "TB1" else { throw RigError.invalidResponse }
        return status == "TB1"
    }

    /// Sets the split transmit mode while addressing VFO B safely.
    ///
    /// Kenwood mode commands operate on the selected receive VFO. Hamlib
    /// therefore switches to VFO B, changes the mode, and restores the
    /// previous receive VFO. TS-990S uses `CB` for its Main/Sub selector;
    /// the other supported Kenwood profiles use `FR` and report the current
    /// VFO in the `IF` response.
    public func setSplitMode(_ mode: Mode) async throws {
        try await withCATTransaction {
            try await setSplitModeInTransaction(mode)
        }
    }

    func setSplitModeInTransaction(_ mode: Mode) async throws {
        let original = try await receiveVFO()
        if original == .b || original == .sub {
            try await setModeInTransaction(mode, vfo: .b)
            return
        }

        try await selectReceiveVFO(.b)
        do {
            try await setModeInTransaction(mode, vfo: .b)
        } catch {
            try? await selectReceiveVFO(original)
            throw error
        }
        try await selectReceiveVFO(original)
    }

    /// Reads the split transmit mode while preserving the selected receive VFO.
    public func getSplitMode() async throws -> Mode {
        try await withCATTransaction {
            try await getSplitModeInTransaction()
        }
    }

    func getSplitModeInTransaction() async throws -> Mode {
        let original = try await receiveVFO()
        if original == .b || original == .sub {
            return try await getModeInTransaction(vfo: .b)
        }

        try await selectReceiveVFO(.b)
        do {
            let mode = try await getModeInTransaction(vfo: .b)
            try await selectReceiveVFO(original)
            return mode
        } catch {
            try? await selectReceiveVFO(original)
            throw error
        }
    }

    private func receiveVFO() async throws -> VFO {
        if splitProfile == .ts990 {
            try await sendCommand("CB")
            let response = try await receiveResponse()
            guard response.count == 3, response.hasPrefix("CB") else {
                throw RigError.invalidResponse
            }
            switch response.dropFirst(2).first {
            case "0": return .main
            case "1": return .sub
            default: throw RigError.invalidResponse
            }
        }

        try await sendCommand("IF")
        let response = try await receiveResponse()
        let chars = Array(response)
        guard chars.count > 30, chars[0] == "I", chars[1] == "F" else {
            throw RigError.invalidResponse
        }
        switch chars[30] {
        case "0": return .a
        case "1": return .b
        default: throw RigError.invalidResponse
        }
    }

    private func selectReceiveVFO(_ vfo: VFO) async throws {
        if splitProfile == .ts990 {
            let digit = (vfo == .b || vfo == .sub) ? "1" : "0"
            try await sendSetCommand("CB\(digit)")
        } else {
            let digit = (vfo == .b || vfo == .sub) ? "1" : "0"
            try await sendSetCommand("FR\(digit)")
        }
    }


}
