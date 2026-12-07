import Foundation

// MARK: - RIT / XIT
//
// Moved out of YaesuCATProtocol.swift in v1.2.19. Set commands go through
// `sendSetCommand` (YaesuCATProtocol+SetCommand.swift).

extension YaesuCATProtocol {

    // MARK: - RIT/XIT Control

    /// Sets the RIT (Receiver Incremental Tuning) state.
    ///
    /// Per Hamlib `rigs/yaesu/newcat.c` `newcat_set_rit`:
    /// - `RC;` (clarifier-clear) prelude — clears any accumulated
    ///   offset so the new value is absolute, not relative.
    /// - `RUnnnn;` (positive offset) or `RDnnnn;` (negative offset) —
    ///   4-digit **unsigned** decimal, direction encoded in the
    ///   command letter (`RU` = up / positive, `RD` = down /
    ///   negative). Hamlib uses `%04ld` with `labs()`.
    /// - `RT1;` to enable, `RT0;` to disable.
    ///
    /// Prior to the v1.2.0 audit fix Swift emitted signed 5-digit
    /// values (`RU+0100;`) which real newcat radios reject — the
    /// `+` sign character is not part of the on-wire format.
    ///
    /// - Parameter state: The desired RIT state (enabled/disabled
    ///   and offset in Hz, -9999 to +9999)
    /// - Throws: `RigError` if operation fails
    public func setRIT(_ state: RITXITState) async throws {
        try await withCATTransaction {
            try await setRITInTransaction(state)
        }
    }

    func setRITInTransaction(_ state: RITXITState) async throws {
        if quirks.usesFTX1ClarifierCommands {
            try await setFTX1Clarifier(state, transmit: false)
            return
        }

        // Validate offset range
        guard abs(state.offset) <= 9999 else {
            throw RigError.invalidParameter("RIT offset must be between -9999 and +9999 Hz")
        }

        // Clear any accumulated offset before setting a new one.
        try await sendSetCommand("RC")

        // Direction encoded in command letter; value is unsigned.
        let magnitude = abs(state.offset)
        let command: String
        if state.offset >= 0 {
            command = String(format: "RU%04d", magnitude)
        } else {
            command = String(format: "RD%04d", magnitude)
        }

        try await sendSetCommand(command)

        // Set RIT ON/OFF
        let enableCommand = state.enabled ? "RT1" : "RT0"
        try await sendSetCommand(enableCommand)
    }

    /// Gets the current RIT state.
    ///
    /// Queries both RIT ON/OFF status and frequency offset.
    ///
    /// - Returns: Current RIT state including enabled status and offset
    /// - Throws: `RigError` if operation fails
    public func getRIT() async throws -> RITXITState {
        try await withCATTransaction {
            try await getRITInTransaction()
        }
    }

    func getRITInTransaction() async throws -> RITXITState {
        if quirks.usesFTX1ClarifierCommands {
            return try await getFTX1Clarifier(transmit: false)
        }

        // Read RIT ON/OFF status
        try await sendCommand("RT")
        let enableResponse = try await receiveResponse()

        // Response format: RTx; where x is 0 or 1
        guard enableResponse.hasPrefix("RT"),
              enableResponse.count >= 3 else {
            throw RigError.invalidResponse
        }

        let enableIndex = enableResponse.index(enableResponse.startIndex, offsetBy: 2)
        let enableChar = enableResponse[enableIndex]
        let enabled = enableChar == "1"

        // Read the RIT offset from the IF; status record, as Hamlib
        // `newcat_get_rit` does (newcat.c:3011-3070): "IF", a 3-digit
        // memory channel, the frequency (`frequencyDigits` digits),
        // then the signed 5-character clarifier offset ("+0100").
        // Pre-v1.2.19 this sent `RC;`, which is the clarifier-CLEAR
        // command (Hamlib newcat_set_rit), so reading RIT reset it.
        try await sendCommand("IF")
        let status = try await receiveResponse()
        let offset = try Self.ritOffset(fromIF: status, frequencyDigits: quirks.frequencyDigits)

        return RITXITState(enabled: enabled, offset: offset)
    }

    /// Sets the XIT (Transmitter Incremental Tuning) switch and offset.
    ///
    /// RIT and XIT share one offset, so this changes the RIT offset too:
    /// `XT1;` / `XT0;`, then `RC;` and `RUnnnn;` / `RDnnnn;` (Hamlib
    /// `newcat_set_xit`, `newcat.c:3077-3128`). The switch goes first, so a
    /// radio without XIT rejects it before the offset is touched.
    ///
    /// - Parameter state: The desired state; the offset is -9999 to +9999 Hz
    /// - Throws: `RigError` if operation fails or unsupported
    public func setXIT(_ state: RITXITState) async throws {
        try await withCATTransaction {
            try await setXITInTransaction(state)
        }
    }

    func setXITInTransaction(_ state: RITXITState) async throws {
        if quirks.usesFTX1ClarifierCommands {
            try await setFTX1Clarifier(state, transmit: true)
            return
        }

        guard abs(state.offset) <= 9999 else {
            throw RigError.invalidParameter("XIT offset must be between -9999 and +9999 Hz")
        }

        try await sendSetCommand(state.enabled ? "XT1" : "XT0")
        try await sendSetCommand("RC")
        if state.offset != 0 {
            try await sendSetCommand(String(format: state.offset > 0 ? "RU%04d" : "RD%04d", abs(state.offset)))
        }
    }

    /// Gets the current XIT switch and the shared clarifier offset.
    ///
    /// - Returns: Current XIT state including enabled status and offset
    /// - Throws: `RigError` if operation fails or unsupported
    public func getXIT() async throws -> RITXITState {
        try await withCATTransaction {
            try await getXITInTransaction()
        }
    }

    func getXITInTransaction() async throws -> RITXITState {
        if quirks.usesFTX1ClarifierCommands {
            return try await getFTX1Clarifier(transmit: true)
        }

        try await sendCommand("XT")
        let response = try await receiveResponse()
        guard response == "XT0" || response == "XT1" else { throw RigError.invalidResponse }

        // Hamlib `newcat_get_xit` reads the same `IF` field as the RIT getter.
        try await sendCommand("IF")
        let status = try await receiveResponse()
        let offset = try Self.ritOffset(fromIF: status, frequencyDigits: quirks.frequencyDigits)
        return RITXITState(enabled: response == "XT1", offset: offset)
    }

    /// Parses the RIT/XIT clarifier offset from an `IF` reply (read
    /// without its `;`).
    ///
    /// Layout: `IF`, 3-digit memory channel, `frequencyDigits` frequency
    /// digits, then a signed 5-character offset such as `+0100` (Hamlib
    /// `newcat_get_rit` offsets 13 / 14 for 8 / 9 frequency digits,
    /// `newcat.c:3044-3066`).
    ///
    /// - Parameters:
    ///   - reply: The `IF` reply.
    ///   - frequencyDigits: Frequency field width for this radio.
    /// - Returns: The offset in Hz.
    /// - Throws: `RigError.invalidResponse` if the reply is too short or
    ///   the field isn't a signed number.
    static func ritOffset(fromIF reply: String, frequencyDigits: Int) throws -> Int {
        let start = 2 + 3 + frequencyDigits
        let chars = Array(reply)
        guard reply.hasPrefix("IF"), chars.count >= start + 5,
              let offset = Int(String(chars[start..<(start + 5)])) else {
            throw RigError.invalidResponse
        }
        return offset
    }
}
