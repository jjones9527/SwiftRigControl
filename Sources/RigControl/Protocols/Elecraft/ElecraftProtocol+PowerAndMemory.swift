import Foundation

extension ElecraftProtocol {
    // MARK: - Power State

    /// Powers the radio on or places it in standby.
    ///
    /// Command: `PS1;` (power on) or `PS0;` (standby).
    ///
    /// - Parameter on: `true` to power on, `false` for standby
    /// - Throws: `RigError` if the command fails
    public func setPowerState(_ on: Bool) async throws {
        try await withCATTransaction {
            try await setPowerStateInTransaction(on)
        }
    }

    func setPowerStateInTransaction(_ on: Bool) async throws {
        let command = on ? "PS1" : "PS0"
        // PS is written without the ID; check (kenwood.c:409-410): a
        // radio going to standby won't answer it. Pre-v1.2.19 the K3 path
        // waited out the timeout for a reply here.
        try await sendSetCommand(command)
    }

    /// Returns `true` if the radio is powered on and responding.
    ///
    /// Queries `PS;` — `PS1` means on, `PS0` or timeout means off.
    ///
    /// - Returns: `true` if responding and powered on
    public func getPowerState() async throws -> Bool {
        try await withCATTransaction {
            try await getPowerStateInTransaction()
        }
    }

    func getPowerStateInTransaction() async throws -> Bool {
        do {
            try await sendCommand("PS")
            let response = try await receiveResponse()
            guard response.hasPrefix("PS"), response.count >= 3 else { return false }
            let idx = response.index(response.startIndex, offsetBy: 2)
            return response[idx] == "1"
        } catch {
            return false
        }
    }

    // MARK: - Memory Channels

    /// Recalls a memory channel to the active VFO.
    ///
    /// Command: `MCnnn;` — Recalls channel nnn.
    ///
    /// - Parameter channel: The memory channel to recall
    /// - Throws: `RigError.invalidParameter` if out of range
    public func setMemoryChannel(_ channel: MemoryChannel) async throws {
        try await withCATTransaction {
            try await setMemoryChannelInTransaction(channel)
        }
    }

    func setMemoryChannelInTransaction(_ channel: MemoryChannel) async throws {
        guard channel.number >= 1, channel.number <= 999 else {
            throw RigError.invalidParameter("Memory channel must be 1–999")
        }
        let command = String(format: "MC%03d", channel.number)
        try await sendSetCommand(command)
    }

    /// Reads the currently selected memory channel number and populates it with
    /// the current VFO state.
    ///
    /// - Parameter number: Channel number (for range validation)
    /// - Returns: `MemoryChannel` populated with current VFO state
    /// - Throws: `RigError` if the command fails
    public func getMemoryChannel(_ number: Int) async throws -> MemoryChannel {
        try await withCATTransaction {
            try await getMemoryChannelInTransaction(number)
        }
    }

    func getMemoryChannelInTransaction(_ number: Int) async throws -> MemoryChannel {
        try await sendCommand("MC")
        let response = try await receiveResponse()
        // Response: MCnnn
        guard response.hasPrefix("MC"), response.count >= 5 else {
            throw RigError.invalidResponse
        }
        let start = response.index(response.startIndex, offsetBy: 2)
        let end = response.index(start, offsetBy: 3)
        guard let channelNumber = Int(response[start..<end]) else { throw RigError.invalidResponse }

        let frequency = try await getFrequencyInTransaction(vfo: .a)
        let mode = try await getModeInTransaction(vfo: .a)

        return MemoryChannel(
            number: channelNumber,
            frequency: frequency,
            mode: mode,
            name: nil
        )
    }

    /// Returns the number of available memory channels for this radio.
    ///
    /// K2 = 10 channels, K3/K3S = 100, K4 = 100, KX2/KX3 = 100.
    ///
    /// - Returns: Memory channel count
    public func getMemoryChannelCount() async throws -> Int {
        try await withCATTransaction {
            try await getMemoryChannelCountInTransaction()
        }
    }

    func getMemoryChannelCountInTransaction() async throws -> Int {
        return isK2 ? 10 : 100
    }

    /// Clears a memory channel.
    ///
    /// Elecraft CAT does not provide a dedicated memory-clear command over serial.
    ///
    /// - Throws: `RigError.unsupportedOperation` always
    public func clearMemoryChannel(_ number: Int) async throws {
        try await withCATTransaction {
            try await clearMemoryChannelInTransaction(number)
        }
    }

    func clearMemoryChannelInTransaction(_ number: Int) async throws {
        throw RigError.unsupportedOperation("Memory channel clear is not supported via Elecraft CAT protocol")
    }
}
