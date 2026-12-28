import Foundation

extension ElecraftProtocol {

    // MARK: - RIT/XIT Control

    /// Sets the RIT (Receiver Incremental Tuning) state.
    ///
    /// The K3, K3S, KX2, KX3 and K4 set the offset too (`RO`, or `RC` for zero);
    /// RIT and XIT share it. The K2 has no `RO`, so there the offset is ignored
    /// and only the on/off state is sent.
    ///
    /// ```swift
    /// try await k3.setRIT(RITXITState(enabled: true, offset: 500))
    /// ```
    ///
    /// - Parameter state: The desired RIT state; the offset is -9999 ... 9999 Hz
    /// - Throws: RigError if operation fails
    public func setRIT(_ state: RITXITState) async throws {
        try await withCATTransaction {
            try await setRITInTransaction(state)
        }
    }

    func setRITInTransaction(_ state: RITXITState) async throws {
        try await setClarifier(state, switch: "RT")
    }

    /// Gets the current RIT state including offset.
    ///
    /// - Returns: Current RIT state with enabled status and offset
    /// - Throws: RigError if operation fails
    public func getRIT() async throws -> RITXITState {
        try await withCATTransaction {
            try await getRITInTransaction()
        }
    }

    func getRITInTransaction() async throws -> RITXITState {
        // Get enabled status
        try await sendCommand("RT")
        let rtResponse = try await receiveResponse()

        let enabled = try Self.parseOnOffReply(rtResponse, command: "RT")

        // Get offset from IF command
        let offset = try await getRITXITOffset()

        return RITXITState(enabled: enabled, offset: offset)
    }

    /// Sets the XIT (Transmitter Incremental Tuning) state.
    ///
    /// The K3, K3S, KX2, KX3 and K4 set the offset too (`RO`, or `RC` for zero);
    /// RIT and XIT share it. The K2 has no `RO`, so there the offset is ignored.
    ///
    /// - Parameter state: The desired XIT state
    /// - Throws: RigError if operation fails
    public func setXIT(_ state: RITXITState) async throws {
        try await withCATTransaction {
            try await setXITInTransaction(state)
        }
    }

    func setXITInTransaction(_ state: RITXITState) async throws {
        try await setClarifier(state, switch: "XT")
    }

    /// Switches RIT (`RT`) or XIT (`XT`) and, except on the K2, writes the
    /// shared offset (Hamlib `set_rit_xit`, `k3.c:3241-3282`).
    private func setClarifier(_ state: RITXITState, switch command: String) async throws {
        // Written even when switching off, as the Icom and Yaesu paths do, so
        // `setRIT(.disabled)` also clears the offset.
        let writesOffset = !isK2
        if writesOffset, !(-9999...9999).contains(state.offset) {
            throw RigError.invalidParameter("RIT/XIT offset must be -9999 ... 9999 Hz")
        }
        try await sendSetCommand(command + (state.enabled ? "1" : "0"))
        if writesOffset {
            try await sendSetCommand(state.offset == 0 ? "RC" : String(format: "RO%+05d", state.offset))
        }
    }

    /// Gets the current XIT state including offset.
    ///
    /// - Returns: Current XIT state with enabled status and offset
    /// - Throws: RigError if operation fails
    public func getXIT() async throws -> RITXITState {
        try await withCATTransaction {
            try await getXITInTransaction()
        }
    }

    func getXITInTransaction() async throws -> RITXITState {
        // Get enabled status
        try await sendCommand("XT")
        let xtResponse = try await receiveResponse()

        let enabled = try Self.parseOnOffReply(xtResponse, command: "XT")

        // Get offset from IF command
        let offset = try await getRITXITOffset()

        return RITXITState(enabled: enabled, offset: offset)
    }

    /// Get RIT/XIT offset in Hz using the IF command.
    ///
    /// Note: The K2 doesn't support direct RIT/XIT offset queries (RO/XO commands),
    /// but the offset is included in the IF (transceiver info) response.
    ///
    /// - Returns: Current RIT/XIT offset in Hz
    /// - Throws: RigError if operation fails
    func getRITXITOffset() async throws -> Int {
        try await sendCommand("IF")
        let response = try await receiveResponse()

        // Response format from K2:
        // IF00014100000     +000011 0002000001 ;
        //   0         1         2         3
        //   0123456789012345678901234567890123456789
        //
        // [00-01]: IF (command)
        // [02-12]: VFO A frequency (11 digits)
        // [13-17]: 5 spaces
        // [18-22]: RIT/XIT offset (sign and 4 digits)
        // [23]   : RIT on/off
        // [24]   : XIT on/off
        // [25-34]: additional status fields
        guard response.hasPrefix("IF"),
              response.count >= 24 else {
            throw RigError.invalidResponse
        }

        // Extract the offset (positions 18-22, KIO2 reference `IF`). Reading
        // a sixth character takes in the RIT flag: +500 became 5000 or 5001.
        let startIndex = response.index(response.startIndex, offsetBy: 18)
        let endIndex = response.index(startIndex, offsetBy: 5)
        let offsetString = String(response[startIndex..<endIndex])

        guard let offset = Int(offsetString) else {
            throw RigError.invalidResponse
        }

        return offset
    }

    /// Clears the RIT/XIT offset to zero.
    ///
    /// This command sets the RIT/XIT offset to zero, regardless of whether RIT or XIT is currently enabled.
    /// The change will be reflected when RIT or XIT is turned on.
    ///
    /// ## K2 Behavior During Transmit
    /// Per the K2 documentation: If this command is sent during transmit, the K2 will return `?;` but will
    /// still set a clear_pending flag. The offset will be cleared as soon as the K2 returns to receive mode,
    /// however briefly. The effect may be delayed depending on keying speed.
    ///
    /// - Throws: RigError if operation fails
    public func clearRITOffset() async throws {
        try await withCATTransaction {
            try await clearRITOffsetInTransaction()
        }
    }

    func clearRITOffsetInTransaction() async throws {
        try await sendSetCommand("RC")
    }

    /// Direction for RIT/XIT offset adjustment
    public enum RITOffsetDirection {
        case up
        case down
    }

    /// Adjusts the RIT/XIT offset by ±10 Hz.
    ///
    /// Increments or decrements the RIT/XIT offset by 10 Hz, even if RIT and XIT are both turned off.
    /// The change will be reflected when RIT or XIT is turned on.
    ///
    /// ## Range
    /// The RIT/XIT offset range under computer control is -9990 to +9990 Hz (±9.99 kHz).
    ///
    /// ## K2 FINE RIT Mode
    /// If FINE RIT mode is enabled on the K2 (narrow filter selected), the RD/RU commands will
    /// adjust the FINE RIT offset by one unit (range -15 to +15) instead of changing the main offset.
    ///
    /// - Parameter direction: Whether to increase (.up) or decrease (.down) the offset
    /// - Throws: RigError if operation fails
    public func adjustRITOffset(direction: RITOffsetDirection) async throws {
        try await withCATTransaction {
            try await adjustRITOffsetInTransaction(direction: direction)
        }
    }

    func adjustRITOffsetInTransaction(direction: RITOffsetDirection) async throws {
        let command = direction == .up ? "RU" : "RD"
        try await sendSetCommand(command)
    }

    // MARK: - Transmit/Receive Status

    /// Gets the current transmit/receive status.
    ///
    /// This is the preferred method to check TX/RX status on Elecraft radios, as it requires
    /// far fewer bytes than the IF command.
    ///
    /// - Returns: `true` if transmitting, `false` if receiving
    /// - Throws: RigError if operation fails or command not supported
    public func getTXStatus() async throws -> Bool {
        try await withCATTransaction {
            try await getTXStatusInTransaction()
        }
    }

    func getTXStatusInTransaction() async throws -> Bool {
        try await sendCommand("TQ")
        let response = try await receiveResponse()

        // TQ0; (RX) or TQ1; (TX)
        return try Self.parseOnOffReply(response, command: "TQ")
    }

    // MARK: - Private Methods

    /// Sends a command to the radio, and (but on the K4) records the prefix
    /// its reply must carry (`ElecraftProtocol+ReplyMatching.swift`).
    func sendCommand(_ command: String) async throws {
        var data = command.data(using: .ascii) ?? Data()
        // Add terminator (semicolon)
        data.append(ElecraftProtocol.terminator)

        if usesQueryReplyMatching { expectReply(to: command) }
        try await transport.write(data)
    }

    /// Receives the reply to the last command, reading past replies with
    /// another prefix as `kenwood_transaction` does (not on the K4).
    ///
    /// For K2 radios, adds a delay after each reply read to prevent buffer
    /// overflow on subsequent commands.
    ///
    /// ## Busy State Detection
    /// Per K2 documentation: Most SET commands cannot be safely handled when the K2 is in a busy state
    /// (transmit, direct frequency entry, scanning). The K2 will respond with `?;` to disallowed commands.
    ///
    /// - Throws: RigError.busy if radio returns `?;` (busy indication)
    /// - Throws: RigError.invalidResponse if response cannot be decoded, or
    ///   when every reply read had the wrong prefix
    func receiveResponse() async throws -> String {
        try await readMatchingReply()
    }

    /// Reads one reply, unchecked: for loops that skip unrelated frames with
    /// their own budget.
    func readReplyFrame() async throws -> String {
        try await receiveResponse(timeout: responseTimeout)
    }

    /// Receives a response, waiting at most `timeout` seconds.
    ///
    /// The K4 confirmation loop passes the time left before its deadline so a
    /// late reply cannot extend the confirmation window (Hamlib `db99ad4`).
    func receiveResponse(timeout: TimeInterval) async throws -> String {
        // Read until semicolon
        let data = try await transport.readUntil(
            terminator: ElecraftProtocol.terminator,
            timeout: timeout
        )

        // Remove the terminator
        var responseData = data
        if responseData.last == ElecraftProtocol.terminator {
            responseData.removeLast()
        }

        guard let response = String(data: responseData, encoding: .ascii) else {
            throw RigError.invalidResponse
        }

        // Check for busy indication (K2 specific)
        // Per documentation: "The K2 will respond with ?; to disallowed commands at such times."
        if isK2 && response == "?" {
            throw RigError.busy
        }

        // K2 timing: Add delay after receiving response to prevent buffer overflow
        // The K2's slower processor needs time to process the command and clear its buffer
        // before accepting the next command
        if isK2 {
            try await CATTransactionGate.pause(nanoseconds: k2CommandDelay)
        }

        return response
    }
}
