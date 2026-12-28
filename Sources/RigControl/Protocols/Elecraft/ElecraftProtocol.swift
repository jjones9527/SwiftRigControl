import Foundation

/// Actor implementing the Elecraft text-based CAT protocol.
///
/// Elecraft radios (K2, K3, K3S, K4, KX2, KX3) use a text-based ASCII protocol
/// where commands are terminated with semicolons.
///
/// Example commands:
/// - `FA14230000;` - Set VFO A to 14.230 MHz
/// - `FA;` - Query VFO A frequency
/// - `MD2;` - Set mode to USB
/// - `TX;` - Enable PTT
///
/// ## K2-Specific Timing Requirements
/// The Elecraft K2 requires a small delay (50ms) between commands to prevent buffer overflow
/// and ensure reliable communication. This protocol automatically adds appropriate delays
/// based on the radio model, so users don't need to implement timing logic in their code.
///
/// Other Elecraft radios (K3, K3S, K4, KX series) have faster processors and larger buffers,
/// so they don't require these delays.
public actor ElecraftProtocol:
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
    SupportsMicGain,
    SupportsCompressorLevel,
    SupportsMonitorGain,
    SupportsRFGain,
    SupportsSquelch,
    SupportsPreamp,
    SupportsAttenuator,
    SupportsRemotePowerState,
    SupportsMemoryChannels,
    SupportsAntenna,
    SupportsVFOOperations,
    SupportsFunctions
{
    /// The serial transport for communication
    public let transport: any SerialTransport

    let transactionGate = CATTransactionGate()

    /// The capabilities of this radio
    public let capabilities: RigCapabilities

    /// Default timeout for radio responses. Per-radio because the
    /// K2's slower processor can take up to 500ms to respond to
    /// band-change frequency sets — Hamlib `k2.c:139` specifies
    /// `.timeout = 2000` for exactly this reason. K3 and later
    /// run comfortably at the 1s default.
    let responseTimeout: TimeInterval

    /// Test-only replacement for the K4 confirmation window, which is
    /// otherwise `responseTimeout` (Hamlib `k4_confirm_value`). Unit tests
    /// widen it so a stalled CI runner cannot expire a real one-second
    /// deadline while scripted replies are still being read.
    var k4ConfirmWindowOverride: TimeInterval?

    /// Sets `k4ConfirmWindowOverride`.
    ///
    /// - Parameter seconds: The confirmation window to use, or `nil` for
    ///   the radio's `responseTimeout`.
    func overrideK4ConfirmWindow(_ seconds: TimeInterval?) {
        k4ConfirmWindowOverride = seconds
    }

    /// Inter-command delay for K2 (nanoseconds).
    ///
    /// The K2's slower processor requires time between commands to
    /// prevent buffer overflow. Matches Hamlib `k2.c:137`
    /// `post_write_delay = 100`ms. Pre-fix value was 50ms which,
    /// under sustained rapid-fire command sequences, could cause
    /// dropped bytes on the K2's UART.
    let k2CommandDelay: UInt64 = 100_000_000  // 100ms — per Hamlib

    /// The two Elecraft command families.
    ///
    /// Hamlib drives the K2 from `rigs/kenwood/k2.c` and every later
    /// Elecraft (K3, K3S, K4, KX2, KX3) from `rigs/kenwood/k3.c`. The
    /// families differ in timing, set-command verification, the mode
    /// table and several level commands.
    public enum Family: Sendable, Equatable {
        /// The K2: 2 s timeout, 100 ms between commands, its own mode
        /// table, `FW` filter width (Hamlib `k2.c`).
        case k2
        /// K3, K3S and K4: 1 s timeout, `ID;`-verified sets, `DT` data
        /// sub-modes, `BW` filter width (Hamlib `k3.c`).
        case k3
        /// KX2 and KX3: the K3 command set, but with their own AF, RF
        /// and mic-gain scales (Hamlib `kx3_set_level` / `kx3_get_level`,
        /// `k3.c:2386-2460`).
        case kx
    }

    /// The specific Elecraft model whose command quirks are in use.
    public enum Model: Sendable, Equatable {
        case k2, k3, k3S, k4, kx2, kx3
    }

    /// Which command family this radio uses.
    public nonisolated let family: Family

    /// The specific model. Hamlib's K4 split transaction differs from the
    /// otherwise shared K3-family path, so family alone is insufficient.
    public nonisolated let model: Model

    /// How CW text goes out with `KY` (Hamlib `kenwood_send_morse`).
    public enum CWMessageForm: Sendable, Equatable {
        /// `KY <text>;`, variable length (K3, K3S, KX2, KX3); stop with
        /// `KY \u{04};` (`k3_stop_morse`, `k3.c:3053-3059`).
        case k3
        /// `KY <text padded to 24>;` (Hamlib's default form); stop with
        /// `KY @;` (`k4_stop_morse`, `k3.c:3047-3051`).
        case k4
        /// `KY <text padded to 24>;` with no stop command (K2, `k2.c:249`).
        case k2
    }

    /// CW message form; see ``CWMessageForm``.
    public nonisolated let cwMessageForm: CWMessageForm

    /// Whether this is a K2 radio (requires command delays).
    ///
    /// Through v1.3.1 this was `capabilities.maxPower <= 15`, which also
    /// matched the 12 W KX2 and 15 W KX3. They then got the K2's 2 s
    /// timeout, 100 ms command delay, unverified sets, AGC codes and
    /// `RA02` attenuator step, none of which Hamlib `k3.c` uses for them.
    var isK2: Bool { family == .k2 }

    /// Command terminator (semicolon)
    static let terminator: UInt8 = 0x3B  // ';'

    /// Initializes a new Elecraft protocol instance.
    ///
    /// ```swift
    /// let kx3 = ElecraftProtocol(
    ///     transport: transport,
    ///     capabilities: RadioCapabilitiesDatabase.Elecraft.kx3,
    ///     family: .k3
    /// )
    /// ```
    ///
    /// - Parameters:
    ///   - transport: The serial transport to use
    ///   - capabilities: The capabilities of this radio model
    ///   - family: The command family. When `nil` it is inferred from
    ///     `capabilities` with ``inferredFamily(for:)``. The
    ///     `RadioDefinition.Elecraft` factories always pass it.
    ///   - cwMessageForm: The `KY` form. When `nil`, `.k2` for the K2
    ///     family and `.k3` otherwise; the K4 factory passes `.k4`.
    ///   - model: The specific radio model. When `nil`, it is inferred from
    ///     the family, capabilities and CW message form.
    public init(
        transport: any SerialTransport,
        capabilities: RigCapabilities,
        family: Family? = nil,
        cwMessageForm: CWMessageForm? = nil,
        model: Model? = nil
    ) {
        self.transport = transport
        self.capabilities = capabilities
        self.family = family ?? Self.inferredFamily(for: capabilities)
        self.cwMessageForm = cwMessageForm ?? (self.family == .k2 ? .k2 : .k3)
        self.model = model ?? Self.inferredModel(
            for: capabilities,
            family: self.family,
            cwMessageForm: self.cwMessageForm
        )
        // K2 needs 2s per Hamlib k2.c:139; K3 and later, including the
        // KX2 and KX3, use 1s (k3.c:718, 877).
        self.responseTimeout = self.family == .k2 ? 2.0 : 1.0
    }

    /// Guesses the family from capabilities, for callers that don't pass
    /// one: a radio of 15 W or less without AM is the K2, one of 15 W or
    /// less with AM is a KX2 (12 W) or KX3 (15 W), anything else K3/K4.
    ///
    /// - Parameter capabilities: The radio's capabilities.
    /// - Returns: `.k2`, `.kx` or `.k3`.
    public static func inferredFamily(for capabilities: RigCapabilities) -> Family {
        guard capabilities.maxPower <= 15 else { return .k3 }
        return capabilities.supportedModes.contains(.am) ? .kx : .k2
    }

    private static func inferredModel(
        for capabilities: RigCapabilities,
        family: Family,
        cwMessageForm: CWMessageForm
    ) -> Model {
        if family == .k2 { return .k2 }
        if family == .kx {
            return capabilities.maxPower <= 12 ? .kx2 : .kx3
        }
        return cwMessageForm == .k4 ? .k4 : .k3
    }

    // MARK: - Connection

    /// The MCU revision from `RVM`, as major × 100 + minor; `.some(nil)`
    /// when the radio answered `?`. Read once per connection.
    var cachedMCURevision: Int??

    /// The `OM` option-module letters. Read once per connection.
    var cachedOptionModules: String?

    /// The operator's `K2` extension digit on the K3 family, restored on
    /// disconnect (`elecraft.c:170-190`, `411-424` at ba5c3640c). Captured
    /// only while nil and cleared only by a restore that worked, so a
    /// reconnect after a failed restore keeps the original. See
    /// `ElecraftProtocol+Handshake.swift`.
    var savedExtensionLevel: Character?

    /// The operator's `AI` digit, restored on disconnect. Same lifetime
    /// rule as ``savedExtensionLevel``.
    var savedAutoInfoMode: Character?

    /// Whether the last ``selectVFO(_:)`` chose VFO B (the K4's sub
    /// receiver). Hamlib keeps the same emulated selection (`k3_set_vfo`,
    /// `k3.c:1780-1788` at 814b01163) and the K4 noise blanker follows it.
    var selectedReceiverIsB = false

    /// Set when a K4 exchange was interrupted (timeout, malformed reply,
    /// cancellation), so a late reply may still be in flight. The next
    /// operation re-establishes an `ID;` boundary first. See
    /// `ElecraftProtocol+CATBoundary.swift`.
    var catBoundaryLost = false

    public func connect() async throws {
        // A fresh stream has nothing in flight; connect flushes input.
        catBoundaryLost = false
        try await withCATTransaction {
            try await connectInTransaction()
        }
    }

    func connectInTransaction() async throws {
        cachedMCURevision = nil
        cachedOptionModules = nil
        selectedReceiverIsB = false
        try await transport.open()
        try await transport.flush()

        // Save the CAT auto-info mode, then turn it off; disconnect puts it
        // back (elecraft.c:380-393 at ba5c3640c). A radio that doesn't
        // answer is left as it is on close.
        captureAutoInfoMode(await readAutoInfoMode())
        try await sendAutoInfoOff()
        try await saveK2ExtensionLevel()
        do {
            try await selectExtendedMode()
        } catch {
            // Hamlib fails the open here (elecraft.c:174-181). Put back what
            // connect changed and close the port, so a late `K2n;` can't be
            // read as the reply to a later command; the next connect flushes.
            await restoreOperatorSettings()
            await transport.close()
            throw error
        }
    }

    /// Closes the port after restoring the `K2` level and auto-info mode
    /// read at connect (`elecraft_close`, `elecraft.c:407-434` at ba5c3640c).
    /// Errors are ignored, as Hamlib ignores them; a value whose restore
    /// failed is kept and restored by the next disconnect.
    public func disconnect() async {
        await transactionGate.acquire()
        await restoreOperatorSettings()
        await transport.close()
        await transactionGate.release()
    }

    // MARK: - Frequency Control

    public func setFrequency(_ hz: UInt64, vfo: VFO) async throws {
        try await withCATTransaction {
            try await setFrequencyInTransaction(hz, vfo: vfo)
        }
    }

    func setFrequencyInTransaction(_ hz: UInt64, vfo: VFO) async throws {
        if model == .k4 {
            // Hamlib 8963b31 k4_set_freq: verified, single-send write.
            try await setK4FrequencyInTransaction(hz, vfo: vfo)
            return
        }
        if usesK3VerifiedWrites {
            // Hamlib e49e472/aa6c530 k3_set_freq: verified, with band-recall delay.
            try await setK3FrequencyInTransaction(hz, vfo: vfo)
            return
        }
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
        let command = enabled ? "TX" : "RX"
        try await sendCommand(command)

        // K2: SET commands don't echo, just add delay
        // Per KIO2 Pgmrs Ref: TX/RX commands only work in SSB and RTTY modes
        if isK2 {
            // K2 needs time to switch TX/RX state
            // TX transition may take longer than standard command delay
            try await CATTransactionGate.pause(nanoseconds: 100_000_000) // 100ms for TX/RX state change
        } else {
            // K3/K4: May not echo either, just delay
            try await CATTransactionGate.pause(nanoseconds: 50_000_000) // 50ms
        }
    }

    public func getPTT() async throws -> Bool {
        try await withCATTransaction {
            try await getPTTInTransaction()
        }
    }

    func getPTTInTransaction() async throws -> Bool {
        // K2 supports TQ (Transmit Query) command - preferred method
        // Per KIO2 Pgmrs Ref: "This is the preferred way to check RX/TX status"
        // For K3/K4, we can also use the IF command which includes TX status

        if isK2 {
            // Use TQ command for K2 (most efficient)
            // Add small delay before query to ensure TX state has stabilized
            try await CATTransactionGate.pause(nanoseconds: 20_000_000) // 20ms
            return try await getTXStatusInTransaction()
        } else {
            // For K3/K4, use IF command which includes TX status
            // IF response format includes 't' field: 1 if TX, 0 if RX
            try await sendCommand("IF")
            let response = try await receiveResponse()

            // IF response format: IF[f]*****+yyyyrx*00tmvspb01*;
            // Position 28 is the TX flag
            guard response.hasPrefix("IF"),
                  response.count >= 29 else {
                throw RigError.invalidResponse
            }

            let txIndex = response.index(response.startIndex, offsetBy: 28)
            return response[txIndex] == "1"
        }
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

        // Every Elecraft takes `PCnnn;` in watts. K2: KIO2 Pgmrs Ref rev E
        // (000-015 QRP, 000-150 with the K2/100). K3 family: Hamlib
        // `k3_set_level` RIG_LEVEL_RFPOWER (k3.c:2023-2027). Through v1.3.1
        // the K3 family sent a percentage of maxPower, which is the same
        // number on the 100 W K3/K3S/K4 but not on the KX2 or KX3.
        if model == .k4 {
            // Hamlib d5b95d29e k4_set_level: PCX range check, then PCnnnL/H.
            try await setK4PowerInTransaction(level)
            return
        }
        let command: String
        if isK2 {
            // Clamped as kenwood_set_level clamps (kenwood.c:4058-4060 at
            // ba5c3640c, to the range it probes from the radio; here 15 W).
            // Through v1.6.0 setPower(-5) wrote `PC-05;`.
            command = String(format: "PC%03d", min(max(level, 0), capabilities.maxPower))
        } else {
            // K22 `PCnnnr`, the form Hamlib writes (k3.c:2673-2676);
            // connect selects K22 (ElecraftProtocol+RadioOptions.swift).
            let watts = min(max(level, 0), capabilities.maxPower)
            command = watts > 15 ? String(format: "PC%03d1", watts) : String(format: "PC%03d0", watts * 10)
        }

        try await sendSetCommand(command)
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
        if model == .k4 {
            // Hamlib d5b95d29e k4_get_level: PCX with explicit units.
            return try await getK4PowerInTransaction()
        }

        try await sendCommand("PC")
        let response = try await receiveResponse()

        // Response format: PCxxx;
        guard response.hasPrefix("PC"),
              response.count >= 5 else {
            throw RigError.invalidResponse
        }

        let startIndex = response.index(response.startIndex, offsetBy: 2)
        let endIndex = response.index(startIndex, offsetBy: 3)
        let valueString = String(response[startIndex..<endIndex])

        guard let value = Int(valueString) else {
            throw RigError.invalidResponse
        }

        // Watts on every Elecraft (k3.c:2325-2345 for the K3 family).
        //
        // The K2 always replies `PCnnnx`, where nnn is watts and x is the
        // power range (0 = 0-15 W, 1 = 0-110 W with the KPA100; KIO2 Pgmrs
        // Ref rev E): `PC0050` is 5 W. Hamlib's K2 reads the same reply as
        // 5 W (`rigctl -m 2021 l RFPOWER` gives 5/15). Through v1.4.1 the
        // K22 reading below was applied to the K2 too and `PC0050` read as
        // 1 W; found on hardware 2026-12-09.
        if isK2 {
            return value
        }

        // A K3-family radio left in K22 extended mode replies `PCnnnx`,
        // where x = 0 means tenths of a watt (k3.c:2345-2348): `PC0500`
        // is 5.0 W. Connect selects K22 on the K3 family, as Hamlib does.
        if response.count == 6 {
            switch response.last {
            case "0": return (value + 5) / 10
            case "1": return value
            default: throw RigError.invalidResponse
            }
        }
        return value
    }


}
