import Foundation

/// Actor implementing the Kenwood CAT protocol for radio control.
///
/// Kenwood radios use a text-based CAT protocol with ASCII commands terminated
/// by semicolons. This protocol is also used by Yaesu modern radios and some
/// other manufacturers (it's a de facto standard).
///
/// Example commands:
/// - `FA14230000;` - Set VFO A to 14.230 MHz
/// - `MD2;` - Set mode to USB
/// - `TX1;` - PTT on
public actor KenwoodProtocol:
    CATProtocol,
    SupportsPower,
    SupportsSplit,
    SupportsSignalStrength,
    SupportsRIT,
    SupportsXIT,
    SupportsAGC,
    SupportsNoiseBlanker,
    SupportsNoiseReduction,
    SupportsNoiseReductionLevel,
    SupportsIFFilter,
    SupportsAFGain,
    SupportsRFGain,
    SupportsSquelch,
    SupportsPreamp,
    SupportsAttenuator,
    SupportsRemotePowerState,
    SupportsMemoryChannels,
    SupportsVFOOperations,
    SupportsFunctions,
    SupportsMicGain,
    SupportsCompressorLevel,
    SupportsMonitorGain,
    SupportsVOXGain,
    SupportsVOXDelay,
    SupportsIFShift,
    SupportsAntenna
{
    /// The serial transport for communication
    public let transport: any SerialTransport

    let transactionGate = CATTransactionGate()

    /// The capabilities of this radio
    public let capabilities: RigCapabilities

    /// Default timeout for radio responses
    private let responseTimeout: TimeInterval = 1.0

    /// Command terminator (semicolon)
    private static let terminator: UInt8 = 0x3B  // ';'

    /// How this radio selects modes, including DATA modes. See
    /// ``KenwoodModeCommandStyle``.
    public let modeStyle: KenwoodModeCommandStyle

    /// Wire formats and scales for level commands. See
    /// ``KenwoodLevelProfile``.
    public let levelProfile: KenwoodLevelProfile

    /// Verified busy-status wire layout, or nil for an unmapped model.
    public let dcdProfile: KenwoodDCDProfile?

    /// Explicit model identity for verified receiver-setting tables.
    public let receiverSettingsModel: KenwoodReceiverSettingsModel?

    /// Verified split command and status paths, independent of level formats.
    public let splitProfile: KenwoodSplitProfile

    /// The memory channel is read from the `IF` reply (`kenwood_get_mem_if`)
    /// rather than `MC`: TS-450S, TS-690S, TS-850S and TS-940S.
    public let readsMemoryChannelFromIF: Bool

    /// The TS-940S reads channels with bank `0` and its own mode table
    /// (`kenwood_get_channel`, kenwood.c:6573; `ts940_mode_table`).
    public let usesTS940Channels: Bool

    /// How this radio writes its RIT/XIT offset.
    public let clarifierStyle: KenwoodClarifierStyle

    /// Maximum number of unrelated replies (for example unsolicited
    /// `FA` / `FB` auto-information) skipped while waiting for the
    /// `ID;` verification reply after a set command.
    static let verifyReplySkipBudget = 4

    /// Initializes a new Kenwood protocol instance.
    ///
    /// - Parameters:
    ///   - transport: The serial transport to use
    ///   - capabilities: The capabilities of this radio model
    ///   - receiverSettingsModel: Optional model-specific tone table and wire layout.
    ///   - modeStyle: How the radio selects modes, especially DATA
    ///     modes. Defaults to ``KenwoodModeCommandStyle/standard``,
    ///     which rejects DATA modes.
    ///   - levelProfile: Per-model level formats. Defaults to
    ///     ``KenwoodLevelProfile/generic``; the `RadioDefinition.Kenwood`
    ///     factories pass the model's profile.
    ///   - dcdProfile: Verified busy-status layout; nil leaves DCD unavailable.
    ///   - splitProfile: Verified split path. Nil preserves model-derived defaults
    ///     and the legacy FT-only path for unmapped adapters.
    ///   - readsMemoryChannelFromIF: Hamlib `kenwood_get_mem_if` models.
    ///   - usesTS940Channels: TS-940S channel layout for native channel reads.
    ///   - clarifierStyle: How the RIT/XIT offset is written.
    public init(
        transport: any SerialTransport,
        capabilities: RigCapabilities,
        receiverSettingsModel: KenwoodReceiverSettingsModel? = nil,
        modeStyle: KenwoodModeCommandStyle = .standard,
        levelProfile: KenwoodLevelProfile = .generic,
        dcdProfile: KenwoodDCDProfile? = nil,
        splitProfile: KenwoodSplitProfile? = nil,
        readsMemoryChannelFromIF: Bool = false,
        usesTS940Channels: Bool = false,
        clarifierStyle: KenwoodClarifierStyle = .offsetCommand
    ) {
        // Connect sends `AI0`, with no `ID` probe and nothing restored; the
        // library's radio definitions pass their Hamlib backend's policy.
        self.init(
            transport: transport, capabilities: capabilities,
            receiverSettingsModel: receiverSettingsModel, modeStyle: modeStyle,
            levelProfile: levelProfile, dcdProfile: dcdProfile, splitProfile: splitProfile,
            readsMemoryChannelFromIF: readsMemoryChannelFromIF,
            usesTS940Channels: usesTS940Channels, clarifierStyle: clarifierStyle,
            autoInformation: .offAtConnect
        )
    }

    /// The full initializer: the public one's parameters plus the `AI`
    /// policy of the radio's Hamlib backend (`KenwoodAutoInformation.swift`).
    init(
        transport: any SerialTransport,
        capabilities: RigCapabilities,
        receiverSettingsModel: KenwoodReceiverSettingsModel? = nil,
        modeStyle: KenwoodModeCommandStyle = .standard,
        levelProfile: KenwoodLevelProfile = .generic,
        dcdProfile: KenwoodDCDProfile? = nil,
        splitProfile: KenwoodSplitProfile? = nil,
        readsMemoryChannelFromIF: Bool = false,
        usesTS940Channels: Bool = false,
        clarifierStyle: KenwoodClarifierStyle = .offsetCommand,
        autoInformation: KenwoodAutoInformationPolicy
    ) {
        self.autoInformation = autoInformation
        self.readsMemoryChannelFromIF = readsMemoryChannelFromIF
        self.usesTS940Channels = usesTS940Channels
        self.transport = transport
        self.capabilities = capabilities
        self.modeStyle = modeStyle
        self.levelProfile = levelProfile
        self.dcdProfile = dcdProfile
        self.receiverSettingsModel = receiverSettingsModel
        self.splitProfile = splitProfile ?? .inferred(model: receiverSettingsModel, levels: levelProfile)
        self.clarifierStyle = clarifierStyle
    }

    /// How connect and disconnect handle `AI` (`KenwoodAutoInformation.swift`).
    let autoInformation: KenwoodAutoInformationPolicy

    /// The `AI` command disconnect sends; nil when nothing is restored.
    var autoInformationToRestore: String?

    /// What the connect-time `ID` probe got; nil before the first connect or
    /// when the policy sends no `ID`.
    var identityAtConnect: KenwoodIdentityProbe?

    /// Last PowerSDR SWR value, retained while receiving (Hamlib starts at zero).
    var powerSDRSWR = 0.0

    // MARK: - Connection: `KenwoodProtocol+Connection.swift`

    // MARK: - Frequency Control

    public func setFrequency(_ hz: UInt64, vfo: VFO) async throws {
        try await withCATTransaction {
            try await setFrequencyInTransaction(hz, vfo: vfo)
        }
    }

    func setFrequencyInTransaction(_ hz: UInt64, vfo: VFO) async throws {
        let command: String
        switch vfo {
        case .a, .main:
            command = String(format: "FA%011llu", hz)
        case .b, .sub:
            command = String(format: "FB%011llu", hz)
        }

        try await sendSetCommand(command)
    }

    public func getFrequency(vfo: VFO) async throws -> UInt64 {
        try await withCATTransaction {
            try await getFrequencyInTransaction(vfo: vfo)
        }
    }

    func getFrequencyInTransaction(vfo: VFO) async throws -> UInt64 {
        let command: String
        switch vfo {
        case .a, .main:
            command = "FA"
        case .b, .sub:
            command = "FB"
        }

        try await sendCommand(command)
        let response = try await receiveResponse()

        // Response format: FAxxxxxxxxxx; or FBxxxxxxxxxx;
        guard response.hasPrefix(command),
              response.count >= command.count + 11 else {
            throw RigError.invalidResponse
        }

        let startIndex = response.index(response.startIndex, offsetBy: command.count)
        let endIndex = response.index(startIndex, offsetBy: 11)
        let freqString = String(response[startIndex..<endIndex])

        guard let freq = UInt64(freqString) else {
            throw RigError.invalidResponse
        }

        return freq
    }

    // MARK: - PTT Control

    public func setPTT(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await setPTTInTransaction(enabled)
        }
    }

    func setPTTInTransaction(_ enabled: Bool) async throws {
        // The canonical Kenwood PTT commands per Hamlib
        // `kenwood_set_ptt` (kenwood.c) are bare `TX;` (transmit)
        // and `RX;` (receive). `TX0;` and `TX1;` are *also* valid
        // but they mean "PTT via mic port" and "PTT via data port"
        // respectively — they are both *keying* commands.
        //
        // Pre-fix code sent `TX0;` for PTT-off, which is actually
        // "PTT on via mic port". On a Kenwood desktop rig, calling
        // `setPTT(false)` therefore keyed the transmitter instead
        // of releasing it. That is exactly the class of bug this
        // audit was scoped to catch.
        let command = enabled ? "TX" : "RX"
        try await sendCommand(command)

        // Kenwood radios do not echo TX/RX.
        try await CATTransactionGate.pause(nanoseconds: 50_000_000)
    }

    public func getPTT() async throws -> Bool {
        try await withCATTransaction {
            try await getPTTInTransaction()
        }
    }

    func getPTTInTransaction() async throws -> Bool {
        // PTT status is read from byte 28 of the `IF;` response,
        // not by re-sending `TX;` (which would key the transmitter
        // — the pre-fix code did exactly that). Matches Hamlib
        // `kenwood_get_ptt` in kenwood.c.
        //
        // The IF response is a fixed-width string; the exact
        // layout is in each radio's programmer's reference but
        // byte 28 (0-indexed) is universally the TX/RX flag
        // across the Kenwood HF line.
        try await sendCommand("IF")
        let response = try await receiveResponse()

        guard response.hasPrefix("IF"), response.count > 28 else {
            throw RigError.invalidResponse
        }

        let idx = response.index(response.startIndex, offsetBy: 28)
        return response[idx] == "1"
    }

    // MARK: - VFO Control

    public func selectVFO(_ vfo: VFO) async throws {
        try await withCATTransaction {
            try await selectVFOInTransaction(vfo)
        }
    }

    func selectVFOInTransaction(_ vfo: VFO) async throws {
        let command: String
        switch vfo {
        case .a, .main:
            command = "FR0"  // Select VFO A for receive
        case .b, .sub:
            command = "FR1"  // Select VFO B for receive
        }

        try await sendSetCommand(command)
    }

    // MARK: - Power Control

    public func setPower(_ level: Int) async throws {
        try await withCATTransaction {
            try await setPowerInTransaction(level)
        }
    }

    func setPowerInTransaction(_ level: Int) async throws {
        guard capabilities.powerControl else {
            throw RigError.unsupportedOperation("Power control not supported")
        }

        // `PC` is watts: Hamlib sends `val.f * power_max` (kenwood.c:3459),
        // with power_max read back from the radio. Through v1.3.1 this
        // sent a percentage of maxPower, the same number on a 100 W radio
        // but half power on the 200 W TS-990S and PC050 on the 10 W TX-500.
        // Divergence: Hamlib caps the TS-480 at 100 W (kenwood.c:3179),
        // which also caps the 200 W TS-480HX; ours goes to maxPower, per
        // the TS-480 manual (PC 005-200 on the HX).
        let watts = min(max(level, 0), capabilities.maxPower)
        try await sendSetCommand(String(format: "PC%03d", watts))
    }

    public func getPower() async throws -> Int {
        try await withCATTransaction {
            try await getPowerInTransaction()
        }
    }

    func getPowerInTransaction() async throws -> Int {
        guard capabilities.powerControl else {
            throw RigError.unsupportedOperation("Power control not supported")
        }

        try await sendCommand("PC")
        let response = try await receiveResponse()

        // Response format: PCnnn; where nnn is watts
        guard response.hasPrefix("PC"),
              response.count >= 5 else {
            throw RigError.invalidResponse
        }

        let startIndex = response.index(response.startIndex, offsetBy: 2)
        let endIndex = response.index(startIndex, offsetBy: 3)

        guard let watts = Int(response[startIndex..<endIndex]) else {
            throw RigError.invalidResponse
        }

        return watts
    }

    // MARK: - Signal Strength

    public func getSignalStrength() async throws -> SignalStrength {
        try await withCATTransaction {
            try await getSignalStrengthInTransaction()
        }
    }

    func getSignalStrengthInTransaction() async throws -> SignalStrength {
        if levelProfile.txMeterStyle == .ts890 {
            return try await ts890SignalStrength()
        }
        // Kenwood uses SM0; for main receiver S-meter
        try await sendCommand("SM0")
        let response = try await receiveResponse()

        // Response format: "SM0nnnn" where nnnn is 0000-0030
        guard response.hasPrefix("SM0"),
              response.count >= 7 else {
            throw RigError.invalidResponse
        }

        let startIndex = response.index(response.startIndex, offsetBy: 3)
        let endIndex = response.index(startIndex, offsetBy: 4)
        let valueString = String(response[startIndex..<endIndex])

        guard let rawValue = Int(valueString) else {
            throw RigError.invalidResponse
        }

        // Kenwood: Similar to Elecraft (0-30 scale)
        // 0-30 represents signal level, approximately 3 units per S-unit
        // S9 is at about 27, above that is S9+ in dB
        let sUnits = min(rawValue / 3, 9)
        let overS9 = sUnits >= 9 ? max((rawValue - 27) * 2, 0) : 0

        return SignalStrength(sUnits: sUnits, overS9: overS9, raw: rawValue)
    }

    // MARK: - Private Methods

    /// Sends a command to the radio.
    func sendCommand(_ command: String) async throws {
        var data = command.data(using: .ascii) ?? Data()
        // Add terminator (semicolon)
        data.append(KenwoodProtocol.terminator)

        try await transport.write(data)
    }

    /// Receives a response from the radio.
    func receiveResponse() async throws -> String {
        // Read until semicolon
        let data = try await transport.readUntil(
            terminator: KenwoodProtocol.terminator,
            timeout: responseTimeout
        )

        // Remove the terminator
        var responseData = data
        if responseData.last == KenwoodProtocol.terminator {
            responseData.removeLast()
        }

        guard let response = String(data: responseData, encoding: .ascii) else {
            throw RigError.invalidResponse
        }

        return response
    }

    /// Sends a set command and confirms the radio accepted it.
    ///
    /// Kenwood set commands produce no reply, so waiting for one only
    /// times out. Like Hamlib `kenwood_transaction`
    /// (`kenwood.c:427-443`), each set is followed by `ID;`, which
    /// always answers. If the radio rejects the set command, its `?;`,
    /// `N;`, `E;` or `O;` arrives before the `ID` reply
    /// (`kenwood.c:518-600`). Unsolicited replies such as `FA` / `FB`
    /// auto-information are skipped, as Hamlib does at
    /// `kenwood.c:691-696`.
    ///
    /// - Parameter command: The set command, without the `;`
    ///   terminator.
    /// - Throws: `RigError.commandFailed` for `?;`,
    ///   `RigError.unsupportedOperation` for `N;`,
    ///   `RigError.serialPortError` for `E;`,
    ///   `RigError.invalidResponse` for `O;` or when no `ID` reply
    ///   arrives within ``verifyReplySkipBudget`` replies, and
    ///   `RigError.timeout` if the radio does not answer at all.
    func sendSetCommand(_ command: String) async throws {
        try await sendCommand(command)
        try await sendCommand("ID")

        for _ in 0..<Self.verifyReplySkipBudget {
            let reply = try await receiveResponse()
            if reply.hasPrefix("ID") {
                return
            }

            let failure: RigError
            switch reply {
            case "?":
                failure = .commandFailed("Radio rejected \(command);")
            case "N":
                failure = .unsupportedOperation("Radio does not support \(command);")
            case "E":
                failure = .serialPortError("Radio reported a communication error for \(command);")
            case "O":
                failure = .invalidResponse
            default:
                // Unsolicited auto-information; keep reading.
                continue
            }

            // The radio still answers the ID; that followed the
            // rejected command. Consume it so the next transaction
            // starts clean.
            _ = try? await receiveResponse()
            throw failure
        }

        throw RigError.invalidResponse
    }
}
