import Foundation

/// Actor implementing the Kenwood TM-family CAT protocol.
///
/// Covers the TM-D710(G) and TM-V71(A) dual-band FM mobile
/// transceivers (2m + 70cm). Both share Hamlib's
/// `rigs/kenwood/tmd710.c` backend and use the same wire protocol.
///
/// Related but distinct from ``THD72Protocol``:
///
/// - **Same:** CR (`\r`) terminator, `TX` / `RX` PTT (no trailing
///   digit).
/// - **Different:** the `FO` command uses **13 comma-separated
///   fields**, not the fixed-position ASCII string TH-D72 / TH-D74
///   use. VFO is embedded as field 0 (hex), not selected via a
///   separate `BC` command.
///
/// ## FO command format
///
/// Per Hamlib `rigs/kenwood/tmd710.c` `tmd710_push_fo()`:
///
/// ```text
/// FO <vfo>,<freq>,<step>,<shift>,<reverse>,<tone>,<ct>,<dcs>,
///    <toneFreq>,<ctFreq>,<dcsVal>,<offset>,<mode>
/// ```
///
/// - `vfo` — 1 digit (0=A/main, 1=B/sub). Written with `%1d`; read
///   as hex `%x` — the printf/scanf asymmetry is Hamlib's, not
///   ours.
/// - `freq` — 10 digits in Hz, zero-padded (`%010.0f`).
/// - `step` through `dcs` — 1 digit each (0/1 flags or small enums).
/// - `toneFreq`, `ctFreq` — 2 digits each.
/// - `dcsVal` — 3 digits.
/// - `offset` — 8 digits (repeater offset in Hz).
/// - `mode` — 1 digit (0=FM, 1=FM-N, 2=AM).
///
/// The radio echoes the entire FO string on both set and get. On
/// set, we fetch → mutate one field → send back — same
/// "modify-in-place" pattern as the TH-D72 backend, matching
/// Hamlib's approach.
public actor TMFamilyCAT:
    CATProtocol,
    SupportsSignalStrength
{

    public let transport: any SerialTransport

    let transactionGate = CATTransactionGate()

    /// tmd710.c / tmv7.c / tmd700.c `.retry`, 3: wrong-prefix replies a query
    /// reads past.
    let wrongReplyRereads = KenwoodReplyPrefix.defaultRereads

    /// The prefix the next query reply must carry (`KenwoodReplyMatching`).
    var expectedReplyPrefix: String?
    public let capabilities: RigCapabilities

    private let responseTimeout: TimeInterval = 2.0

    /// CR terminator used by TH-series Kenwood handhelds and mobiles
    /// (EOM_TH in Hamlib).
    private static let terminator: UInt8 = 0x0D

    /// Whether connect starts with kenwood_open's `ID` probe: the TM-V71(A)
    /// opens with `kenwood_open` (tmd710.c:520), the TM-D710(G) with
    /// `tmd710_open`, which sends no `ID` (`KenwoodHandheldIdentity.swift`).
    let probesIdentityAtConnect: Bool

    /// What the connect-time `ID` probe got; nil before the first connect
    /// or when ``probesIdentityAtConnect`` is false.
    var identityAtConnect: KenwoodIdentityProbe?

    /// The `AI` command disconnect sends (TM-V71(A), `kenwood_close`); nil
    /// when nothing is restored (`KenwoodAutoInformation.swift`).
    var autoInformationToRestore: String?

    /// Creates a TM-family protocol instance over the given transport.
    ///
    /// Connect sends no `ID`, as Hamlib's TM-D710(G) open; the library's
    /// TM-V71(A) definition adds the probe its Hamlib open sends.
    public init(transport: any SerialTransport, capabilities: RigCapabilities) {
        self.init(transport: transport, capabilities: capabilities, probesIdentityAtConnect: false)
    }

    init(transport: any SerialTransport, capabilities: RigCapabilities, probesIdentityAtConnect: Bool) {
        self.transport = transport
        self.capabilities = capabilities
        self.probesIdentityAtConnect = probesIdentityAtConnect
    }

    // MARK: - Connection

    public func connect() async throws {
        try await withCATTransaction {
            try await connectInTransaction()
        }
    }

    func connectInTransaction() async throws {
        try await transport.open()
        try await transport.flush()
    }

    /// Writes back the `AI` state read at connect where Hamlib's close does
    /// (TM-V71(A), `kenwood_close`), then closes the port.
    public func disconnect() async {
        await transactionGate.acquire()
        if let command = autoInformationToRestore {
            autoInformationToRestore = nil
            await KenwoodAutoInformation.writeHandheld(
                on: command == "AI1", .hfForm,
                send: { try await sendCommand($0) }, receive: { try await readReplyFrame() })
        }
        await transport.close()
        await transactionGate.release()
    }

    // MARK: - Frequency

    public func setFrequency(_ hz: UInt64, vfo: VFO) async throws {
        try await withCATTransaction {
            try await setFrequencyInTransaction(hz, vfo: vfo)
        }
    }

    func setFrequencyInTransaction(_ hz: UInt64, vfo: VFO) async throws {
        var fo = try await fetchFO(vfo: vfo)
        fo[1] = String(format: "%010llu", hz)
        try await pushFO(fo)
    }

    public func getFrequency(vfo: VFO) async throws -> UInt64 {
        try await withCATTransaction {
            try await getFrequencyInTransaction(vfo: vfo)
        }
    }

    func getFrequencyInTransaction(vfo: VFO) async throws -> UInt64 {
        let fo = try await fetchFO(vfo: vfo)
        guard fo.count >= 2, let freq = UInt64(fo[1]) else {
            throw RigError.invalidResponse
        }
        return freq
    }

    // MARK: - Mode

    public func setMode(_ mode: Mode, vfo: VFO) async throws {
        try await withCATTransaction {
            try await setModeInTransaction(mode, vfo: vfo)
        }
    }

    func setModeInTransaction(_ mode: Mode, vfo: VFO) async throws {
        let modeIndex = try Self.modeToTMD710Index(mode)
        var fo = try await fetchFO(vfo: vfo)
        guard fo.count >= 13 else { throw RigError.invalidResponse }
        fo[12] = "\(modeIndex)"
        try await pushFO(fo)
    }

    public func getMode(vfo: VFO) async throws -> Mode {
        try await withCATTransaction {
            try await getModeInTransaction(vfo: vfo)
        }
    }

    func getModeInTransaction(vfo: VFO) async throws -> Mode {
        let fo = try await fetchFO(vfo: vfo)
        guard fo.count >= 13, let idx = Int(fo[12]) else {
            throw RigError.invalidResponse
        }
        return try Self.tmd710IndexToMode(idx)
    }

    // MARK: - PTT

    public func setPTT(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await setPTTInTransaction(enabled)
        }
    }

    func setPTTInTransaction(_ enabled: Bool) async throws {
        try await sendCommand(enabled ? "TX" : "RX")
        // Hamlib tmd710_set_ptt reads the ack into `ackbuf` (tmd710.c:2385-2391,
        // 8e7062d); this said the opposite through v1.4.1. See KenwoodHandheldPTTAck.
        try await readKenwoodPTTAck(enabled: enabled) { try await readReplyFrame() }
    }

    public func getPTT() async throws -> Bool {
        try await withCATTransaction {
            try await getPTTInTransaction()
        }
    }

    func getPTTInTransaction() async throws -> Bool {
        // TM-family has no CAT query for TX state. Return false
        // conservatively — matches THD72Protocol behavior.
        return false
    }

    // MARK: - VFO

    /// Selects band A (`.a`/`.main`) or B (`.b`/`.sub`) for control and PTT.
    ///
    /// Hamlib `tmd710_set_vfo` (`tmd710.c:1960-2010`) puts the band in VFO
    /// mode with `VM n,0`, then moves control and PTT to it with `BC n,n`.
    /// Each command must be echoed back. Frequency, mode and receiver
    /// settings keep addressing a band directly through `FO`. Through
    /// v1.4.1 this was a silent no-op.
    ///
    /// - Parameter vfo: The band to select.
    /// - Throws: `RigError.commandFailed` if the radio rejects or does not
    ///   echo a command.
    public func selectVFO(_ vfo: VFO) async throws {
        try await withCATTransaction {
            try await selectVFOInTransaction(vfo)
        }
    }

    func selectVFOInTransaction(_ vfo: VFO) async throws {
        let band = (vfo == .b || vfo == .sub) ? 1 : 0
        try await sendEchoedCommand("VM \(band),0")
        try await sendEchoedCommand("BC \(band),\(band)")
    }

    /// Reads the control band from `BC c,p` (Hamlib `tmd710_get_vfo_num`).
    /// `get_vfo` and connect add the band's `VM` read
    /// (`TMFamilyCAT+ControlBand.swift`).
    func controlBandInTransaction() async throws -> VFO {
        try await sendCommand("BC")
        let reply = try await receiveResponse()
        guard reply.hasPrefix("BC "), let control = reply.dropFirst(3).split(separator: ",").first else {
            throw RigError.invalidResponse
        }
        switch control {
        case "0": return .a
        case "1": return .b
        default: throw RigError.invalidResponse
        }
    }

    /// Sends a set command that the TM family echoes; rejects `?`/`N`.
    func sendEchoedCommand(_ command: String) async throws {
        try await sendCommand(command)
        let reply = try await receiveResponse()
        guard reply == command else {
            throw RigError.commandFailed("Radio did not accept \(command) (replied \(reply))")
        }
    }

    // MARK: - Signal strength

    public func getSignalStrength() async throws -> SignalStrength {
        try await withCATTransaction {
            try await getSignalStrengthInTransaction()
        }
    }

    func getSignalStrengthInTransaction() async throws -> SignalStrength {
        // Hamlib maps this to the SM command. Response format is
        // "SM 0,<s-meter>\r" with s-meter as 2-digit decimal.
        try await sendCommand("SM 0")
        let response = try await receiveResponse()

        let parts = response.split(separator: ",")
        guard parts.count >= 2, let s = Int(parts[1].trimmingCharacters(in: .whitespaces)) else {
            throw RigError.invalidResponse
        }
        return SignalStrength(sUnits: min(9, s), raw: s)
    }

    // MARK: - Wire helpers

    /// Fetches the current FO state for the given VFO and returns
    /// its 13 comma-separated fields.
    private func fetchFO(vfo: VFO) async throws -> [String] {
        let vfoIndex = (vfo == .b || vfo == .sub) ? "1" : "0"
        try await sendCommand("FO \(vfoIndex)")
        let response = try await receiveResponse()
        let fields = try parseFO(response)
        guard fields[0] == vfoIndex else { throw RigError.invalidResponse }
        return fields
    }

    /// Writes back a mutated FO state. Consumes the echo.
    private func pushFO(_ fields: [String]) async throws {
        guard fields.count == 13 else {
            throw RigError.invalidResponse
        }
        // Reassemble command exactly as `tmd710_push_fo()` snprintf
        // does — VFO as 1d, freq as 10d, etc. The `fields` array
        // already has the correctly-formatted strings from
        // `parseFO` (they came off the wire in canonical form),
        // so we just join.
        let body = fields.joined(separator: ",")
        try await sendCommand("FO \(body)")
        _ = try await receiveResponse()
    }

    /// Parses a response like `FO 0,0146000000,0,0,0,0,0,0,00,00,000,00000000,0`
    /// into its 13 fields (the leading `FO ` is stripped).
    private func parseFO(_ response: String) throws -> [String] {
        guard response.hasPrefix("FO ") else {
            throw RigError.invalidResponse
        }
        let body = String(response.dropFirst(3))
        let parts = body.split(separator: ",").map(String.init)
        guard parts.count == 13 else {
            throw RigError.invalidResponse
        }
        return parts
    }

    /// Writes `command` and records the prefix its reply must carry.
    func sendCommand(_ command: String) async throws {
        var data = command.data(using: .ascii) ?? Data()
        data.append(Self.terminator)
        expectReply(to: command)
        try await transport.write(data)
    }

    /// Reads the reply to the last command, reading past replies with another
    /// prefix as tmd710.c's `kenwood_transaction` does (`KenwoodReplyMatching.swift`).
    func receiveResponse() async throws -> String {
        try await readMatchingReply()
    }

    /// Reads one reply, unchecked.
    func readReplyFrame() async throws -> String {
        let data = try await transport.readUntil(
            terminator: Self.terminator,
            timeout: responseTimeout
        )
        var responseData = data
        if responseData.last == Self.terminator {
            responseData.removeLast()
        }
        guard let response = String(data: responseData, encoding: .ascii) else {
            throw RigError.invalidResponse
        }
        return response
    }

    // MARK: - Mode encoding

    /// Cross-checked against Hamlib `rigs/kenwood/tmd710.c` mode
    /// mapping: FM=0, FMN=1, AM=2. Matches TH-D72 by coincidence.
    internal static func modeToTMD710Index(_ mode: Mode) throws -> Int {
        switch mode {
        case .fm:  return 0
        case .fmN: return 1
        case .am:  return 2
        default:
            throw RigError.unsupportedOperation(
                "Mode \(mode.rawValue) not supported by TM-D710 / TM-V71"
            )
        }
    }

    internal static func tmd710IndexToMode(_ index: Int) throws -> Mode {
        switch index {
        case 0: return .fm
        case 1: return .fmN
        case 2: return .am
        default: throw RigError.invalidResponse
        }
    }
}
