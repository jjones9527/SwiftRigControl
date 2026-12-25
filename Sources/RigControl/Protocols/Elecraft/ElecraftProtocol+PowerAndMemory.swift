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
    /// Command: `MCnnn;` (K3 family). Regular memories are 000-099 and the
    /// per-band quick memories M1-M4 are `100 + band × 4 + (Mn - 1)`, up to
    /// 199 for band 24 (K3S/K3/KX3/KX2 Programmer's Reference rev. G4, MC,
    /// p. 15). The radio ignores a set to an invalid memory. Hamlib has no
    /// Elecraft `set_mem` (`rigs/kenwood/k3.c`, `k2.c` at ba5c3640c), so this
    /// follows the reference. The K4 reference lists `MC` as pending; the
    /// K3 range is assumed there.
    ///
    /// ```swift
    /// try await elecraft.setMemoryChannel(MemoryChannel(number: 0, frequency: 0, mode: .usb))
    /// ```
    ///
    /// - Parameter channel: The memory channel to recall; only `number` is used.
    /// - Throws: `RigError.unsupportedOperation` on the K2, whose KIO2
    ///   reference (rev E) has no `MC` command; `RigError.invalidParameter`
    ///   outside 0 ... 199.
    public func setMemoryChannel(_ channel: MemoryChannel) async throws {
        try await withCATTransaction {
            try await setMemoryChannelInTransaction(channel)
        }
    }

    func setMemoryChannelInTransaction(_ channel: MemoryChannel) async throws {
        try requireMemoryChannelCommand()
        // Through v1.6.0 channel 0 was refused and 200-999 were sent.
        guard (0...199).contains(channel.number) else {
            throw RigError.invalidParameter("Memory channel must be 0–199 (got \(channel.number))")
        }
        let command = String(format: "MC%03d", channel.number)
        try await sendSetCommand(command)
    }

    /// Reads the currently selected memory channel number and populates it with
    /// the current VFO state.
    ///
    /// - Parameter number: Channel number (for range validation)
    /// - Returns: `MemoryChannel` populated with current VFO state
    /// - Throws: `RigError.unsupportedOperation` on the K2 (no `MC` in
    ///   KIO2 rev E), or `RigError` if the command fails
    public func getMemoryChannel(_ number: Int) async throws -> MemoryChannel {
        try await withCATTransaction {
            try await getMemoryChannelInTransaction(number)
        }
    }

    func getMemoryChannelInTransaction(_ number: Int) async throws -> MemoryChannel {
        try requireMemoryChannelCommand()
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

    /// The KIO2 reference (K2, rev E) has no `MC` command, so a K2 would
    /// ignore `MCnnn;` (sets are not confirmed on the K2) or answer `MC;`
    /// with an error. Through v1.6.0 both were sent.
    private func requireMemoryChannelCommand() throws {
        if isK2 {
            throw RigError.unsupportedOperation("The K2 has no memory-channel CAT command (KIO2 rev E)")
        }
    }

    /// Returns the number of available memory channels for this radio.
    ///
    /// K3/K3S = 100, K4 = 100, KX2/KX3 = 100. The K2 reports 0: its ten
    /// front-panel memories have no CAT command (KIO2 rev E has no `MC`), so
    /// none are reachable, and 0 is what the Icom models without a CAT
    /// channel list report (IC-R6). Hamlib's K2 lists no memory channels
    /// either, only CW message slots (`k2.c:165-168` at ba5c3640c).
    ///
    /// - Returns: Memory channel count
    public func getMemoryChannelCount() async throws -> Int {
        try await withCATTransaction {
            try await getMemoryChannelCountInTransaction()
        }
    }

    func getMemoryChannelCountInTransaction() async throws -> Int {
        return isK2 ? 0 : 100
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
