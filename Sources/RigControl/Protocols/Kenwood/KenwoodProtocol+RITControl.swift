import Foundation

// RIT / XIT for Kenwood-protocol radios (RT / XT / RC / RU / RD, RF on the
// TS-890S and TS-990S). Reads never send `RC`: it clears the offset.

extension KenwoodProtocol {
    // MARK: - RIT/XIT Control

    /// Sets the RIT (Receiver Incremental Tuning) switch and offset.
    ///
    /// RIT and XIT share the offset. How it is written depends on the model
    /// (``KenwoodClarifierStyle``).
    ///
    /// ```swift
    /// try await radio.setRIT(RITXITState(enabled: true, offset: 500))
    /// ```
    ///
    /// - Parameter state: The desired state; the offset is -9999 ... 9999 Hz
    /// - Throws: `RigError` if the radio rejects a command or has no RIT
    public func setRIT(_ state: RITXITState) async throws {
        try await withCATTransaction {
            try await setRITInTransaction(state)
        }
    }

    func setRITInTransaction(_ state: RITXITState) async throws {
        try await setClarifier(state, switch: "RT")
    }

    /// Gets the current RIT switch and offset.
    ///
    /// - Returns: Current RIT state
    /// - Throws: `RigError` if operation fails
    public func getRIT() async throws -> RITXITState {
        try await withCATTransaction {
            try await getRITInTransaction()
        }
    }

    func getRITInTransaction() async throws -> RITXITState {
        try await getClarifier(switch: "RT")
    }

    /// Sets the XIT (Transmitter Incremental Tuning) switch and offset.
    ///
    /// RIT and XIT share the offset, so this changes the RIT offset too.
    ///
    /// - Parameter state: The desired state; the offset is -9999 ... 9999 Hz
    /// - Throws: `RigError` if the radio rejects a command or has no XIT
    public func setXIT(_ state: RITXITState) async throws {
        try await withCATTransaction {
            try await setXITInTransaction(state)
        }
    }

    func setXITInTransaction(_ state: RITXITState) async throws {
        try await setClarifier(state, switch: "XT")
    }

    /// Gets the current XIT switch and the shared offset.
    ///
    /// - Returns: Current XIT state
    /// - Throws: `RigError` if operation fails
    public func getXIT() async throws -> RITXITState {
        try await withCATTransaction {
            try await getXITInTransaction()
        }
    }

    func getXITInTransaction() async throws -> RITXITState {
        try await getClarifier(switch: "XT")
    }

    // MARK: - Switch only

    /// Turns the RIT (`RT`) or XIT (`XT`) switch on or off, leaving the offset alone.
    ///
    /// This is Hamlib's `RIG_FUNC_RIT` / `RIG_FUNC_XIT` on radios whose offset
    /// commands are not available (``KenwoodClarifierStyle/switchOnly``).
    ///
    /// ```swift
    /// if let kenwood = await rig.rawProtocol as? KenwoodProtocol {
    ///     try await kenwood.setClarifierSwitch(xit: false, enabled: true)  // RT1;
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - xit: `true` for XIT (`XT`), `false` for RIT (`RT`).
    ///   - enabled: The switch state.
    /// - Throws: `RigError.unsupportedOperation` if the radio has no RIT/XIT,
    ///   or a transport error.
    public func setClarifierSwitch(xit: Bool, enabled: Bool) async throws {
        if case .unsupported = clarifierStyle {
            throw RigError.unsupportedOperation("RIT/XIT is not supported on this radio")
        }
        try await withCATTransaction {
            try await sendSetCommand((xit ? "XT" : "RT") + (enabled ? "1" : "0"))
        }
    }

    /// Reads the RIT (`RT`) or XIT (`XT`) switch without reading the offset.
    ///
    /// - Parameter xit: `true` for XIT (`XT`), `false` for RIT (`RT`).
    /// - Returns: `true` if the switch is on.
    /// - Throws: `RigError.unsupportedOperation` if the radio has no RIT/XIT,
    ///   `RigError.invalidResponse` for a reply other than `RT0`/`RT1`.
    public func clarifierSwitch(xit: Bool) async throws -> Bool {
        if case .unsupported = clarifierStyle {
            throw RigError.unsupportedOperation("RIT/XIT is not supported on this radio")
        }
        return try await withCATTransaction {
            try await readClarifierSwitch(xit ? "XT" : "RT")
        }
    }

    private func readClarifierSwitch(_ command: String) async throws -> Bool {
        try await sendCommand(command)
        let reply = try await receiveResponse()
        guard reply == command + "0" || reply == command + "1" else {
            throw RigError.invalidResponse
        }
        return reply == command + "1"
    }

    // MARK: - Shared clarifier

    private func requireClarifier() throws {
        switch clarifierStyle {
        case .unsupported:
            throw RigError.unsupportedOperation("RIT/XIT is not supported on this radio")
        case .switchOnly:
            throw RigError.unsupportedOperation("This radio has no RIT/XIT offset commands; use setClarifierSwitch")
        default:
            return
        }
    }

    private func setClarifier(_ state: RITXITState, switch command: String) async throws {
        try requireClarifier()
        guard (-9999...9999).contains(state.offset) else {
            throw RigError.invalidParameter("RIT/XIT offset must be between -9999 and +9999 Hz")
        }

        if clarifierStyle == .relativeOffset {
            try await sendSetCommand(command + (state.enabled ? "1" : "0"))
            let change = try await state.offset - clarifierOffset()
            if change != 0 {
                try await sendSetCommand(Self.offsetStep(change))
            }
            return
        }

        // `RC` only works while a clarifier is on (Hamlib `ts590.c:1109`).
        try await sendSetCommand(command + "1")
        try await sendSetCommand("RC")
        if case .steps(let hertz) = clarifierStyle {
            let size = max(1, hertz)
            for _ in 0..<((abs(state.offset) + size / 2) / size) {
                try await sendSetCommand(state.offset > 0 ? "RU" : "RD")
            }
        } else if state.offset != 0 {
            try await sendSetCommand(Self.offsetStep(state.offset))
        }
        if !state.enabled {
            try await sendSetCommand(command + "0")
        }
    }

    private static func offsetStep(_ hertz: Int) -> String {
        (hertz > 0 ? "RU" : "RD") + String(format: "%05d", abs(hertz))
    }

    private func getClarifier(switch command: String) async throws -> RITXITState {
        try requireClarifier()
        let enabled = try await readClarifierSwitch(command)
        return RITXITState(enabled: enabled, offset: try await clarifierOffset())
    }

    /// The shared RIT/XIT offset in Hz.
    private func clarifierOffset() async throws -> Int {
        if clarifierStyle == .relativeOffset {
            // `RF` + direction (0 up, 1 down) + 4 digits (Hamlib `kenwood_get_rit_new`).
            try await sendCommand("RF")
            let reply = Array(try await receiveResponse())
            guard reply.count == 7, String(reply[0..<2]) == "RF", reply[2] == "0" || reply[2] == "1",
                  let magnitude = Int(String(reply[3...])), magnitude >= 0 else {
                throw RigError.invalidResponse
            }
            return reply[2] == "1" ? -magnitude : magnitude
        }

        // The `IF` offset field ends at index 22. Its sign is at 17 (6-character
        // field) or 18 (5-character field), as Hamlib's `kenwood_get_rit` and
        // `ts590_get_rit` read it.
        try await sendCommand("IF")
        let reply = Array(try await receiveResponse())
        guard reply.count >= 23, String(reply[0..<2]) == "IF" else {
            throw RigError.invalidResponse
        }
        let start = reply[17] == "+" || reply[17] == "-" ? 17 : 18
        guard let offset = Int(String(reply[start..<23]).trimmingCharacters(in: .whitespaces)) else {
            throw RigError.invalidResponse
        }
        return offset
    }
}
