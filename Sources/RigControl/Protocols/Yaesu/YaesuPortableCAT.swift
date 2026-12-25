import Foundation

/// Actor implementing the pre-newcat Yaesu binary CAT protocol used
/// by the FT-817 family of portable/mobile radios.
///
/// This is the "5-byte fixed frame" CAT that Yaesu shipped with the
/// FT-817 (2000) and reused for the FT-818, FT-857, FT-857D, FT-897,
/// FT-897D and mcHF. (The FT-100 and FT-920 use the same 5-byte frame
/// but the legacy parameter layout; see ``YaesuFT100CAT`` and
/// ``YaesuFT1000MPCAT``.) It has **nothing in common** with the
/// semicolon-terminated `newcat` CAT used by the FT-950 / FT-991 /
/// FTdx / FT-710 line — those live in ``YaesuCATProtocol``. Trying
/// to drive an FT-817-family radio with newcat commands returns
/// silence.
///
/// ## Frame layout
///
/// Every command is exactly 5 bytes:
///
/// ```text
/// [ P1, P2, P3, P4, Opcode ]
/// ```
///
/// - The opcode identifies the command.
/// - P1-P4 hold parameters (frequency BCD, mode selector, etc.), or
///   zero for opcode-only commands.
/// - No checksum, no terminator, no framing bytes.
///
/// ## Wire semantics
///
/// - **Set commands** (frequency, mode, PTT): the radio replies with
///   a single ACK byte after the 5-byte command. `0x00` = OK. Cross-
///   checked against Hamlib `rigs/yaesu/ft817.c` `ft817_read_ack()`
///   (line ~1424).
/// - **Status commands** (`get freq+mode` = opcode `0x03`,
///   `get TX status` = opcode `0xF7`): the radio replies with a
///   multi-byte payload without an ACK. Frame layout below.
///
/// ## Set frequency (opcode 0x01)
///
/// ```text
/// bytes 0-3: frequency in 10-Hz units, packed as 8-digit big-endian BCD
/// byte 4:    0x01
/// ```
///
/// The FT-817 truncates to 10 Hz. Cross-checked against Hamlib
/// `ft817_set_freq()` (line ~1501) — `to_bcd_be(data, freq/10, 8)`.
///
/// ## Get frequency + mode (opcode 0x03)
///
/// Send `[0,0,0,0,0x03]`. The radio replies with 5 bytes:
///
/// ```text
/// bytes 0-3: current frequency, 10-Hz units, 8-digit big-endian BCD
/// byte 4:    mode selector; bit 7 = narrow flag, bits 0-6 = mode
/// ```
///
/// Cross-checked against Hamlib `ft817_get_freq()` (line ~891) —
/// `from_bcd_be(p->fm_status, 8)`.
///
/// ## PTT
///
/// - Set PTT on: `[0,0,0,0,0x08]`, ACK-terminated.
/// - Set PTT off: `[0,0,0,0,0x88]`, ACK-terminated.
/// - Get PTT state: send `[0,0,0,0,0xF7]`. Radio replies with 1 byte;
///   `0xFF` = no TX, anything else = transmitting. Cross-checked
///   against Hamlib `ft817_get_ptt()` — `*ptt = tx_status != 0xff`.
///
/// ## Mode set (opcode 0x07)
///
/// Send `[modeSelector, 0, 0, 0, 0x07]`. Selectors are:
///
/// | Mode      | Selector |
/// | --------- | -------- |
/// | LSB       | 0x00     |
/// | USB       | 0x01     |
/// | CW        | 0x02     |
/// | CW-R      | 0x03     |
/// | AM        | 0x04     |
/// | FM        | 0x08     |
/// | FM-N      | 0x88     |
/// | DIG       | 0x0A     |
/// | PKT       | 0x0C     |
///
/// Cross-checked against Hamlib `rigs/yaesu/ft817.c` command table
/// (lines 183-192).
///
/// ## VFO selection (opcode 0x81)
///
/// The FT-817 family has a single toggle command: `[0,0,0,0,0x81]`
/// flips A ↔ B. There is no direct "select A" or "select B", so
/// `selectVFO(_:)` reads the selected VFO from EEPROM and toggles when
/// it differs, as Hamlib's `ft817_set_vfo` / `ft857_set_vfo` do.
/// Frequency and mode for another VFO select it, operate and select the
/// previous VFO again. See `YaesuPortableCAT+VFOSelection.swift`.
public actor YaesuPortableCAT:
    CATProtocol,
    SupportsSignalStrength,
    SupportsTXMeters
{

    public let transport: any SerialTransport

    let transactionGate = CATTransactionGate()
    let dcsCodeEnablesEncoder: Bool
    let antennaModel: YaesuPortableAntennaModel?
    /// Whether CAT can switch the clarifier (`05`/`85`); false on the FT-897D,
    /// whose Hamlib caps omit RIG_FUNC_RIT (ft897.c:420).
    let hasClarifierSwitch: Bool
    /// Which Hamlib TX-meter routine the model uses; nil for models without one.
    let txMeterStyle: TXMeterStyle?
    /// FT-817/818 only: Hamlib keeps one cached value (`p->swr`) that every TX
    /// level returns while the radio is not keyed, so the last meter read wins.
    var lastTXMeterValue: Double = 0
    /// How this model reads and changes its selected VFO.
    let vfoSelection: YaesuPortableVFOSelection
    /// FT-857 family: set once an EEPROM VFO read fails; later reads use
    /// ``lastKnownVFO``, as Hamlib's `ft857_get_vfo` does.
    var vfoReadUnavailable = false
    /// The VFO last read from EEPROM, adjusted for every toggle sent since.
    var lastKnownVFO: VFO = .a
    public let capabilities: RigCapabilities

    /// How long to wait for the ACK byte after a set command, or the
    /// status payload after a get command. Hamlib default retry is
    /// small; 1s is generous for macOS USB-serial round-trips.
    private let responseTimeout: TimeInterval = 1.0

    /// Creates a Yaesu portable CAT protocol instance.
    ///
    /// - Parameters:
    ///   - transport: Serial transport (typically a `/dev/cu.usbserial-*`
    ///     port). Baud rate is set by the transport, not this
    ///     protocol; see the per-radio factory in
    ///     ``RadioDefinition/Yaesu``.
    ///   - capabilities: Radio capability set. Usually one of the
    ///     ``RadioCapabilitiesDatabase/Yaesu/ft817`` /
    ///     ``RadioCapabilitiesDatabase/Yaesu/ft857`` etc. entries.
    /// - Parameter dcsCodeEnablesEncoder: True for FT-857/897 variants; FT-817/818 store the code without enabling an encoder.
    /// - Parameter antennaModel: Explicit read-only FT-817/818 EEPROM antenna map; absent for other models.
    /// - Parameter txMeterStyle: The model's TX-meter routine (`YaesuPortableCAT+TXMeters.swift`); nil when none is ported.
    /// - Parameter hasClarifierSwitch: Whether CAT can switch the clarifier on and off; false for the FT-897D.
    /// - Parameter vfoSelection: How the model reads and changes its selected VFO. The default,
    ///   ``YaesuPortableVFOSelection/currentOnly``, acts on the current VFO and refuses VFO B.
    public init(transport: any SerialTransport, capabilities: RigCapabilities, dcsCodeEnablesEncoder: Bool = false, antennaModel: YaesuPortableAntennaModel? = nil, txMeterStyle: TXMeterStyle? = nil, hasClarifierSwitch: Bool = true, vfoSelection: YaesuPortableVFOSelection = .currentOnly) {
        self.vfoSelection = vfoSelection
        self.txMeterStyle = txMeterStyle
        self.hasClarifierSwitch = hasClarifierSwitch
        self.transport = transport
        self.capabilities = capabilities
        self.dcsCodeEnablesEncoder = dcsCodeEnablesEncoder
        self.antennaModel = antennaModel
    }

    // MARK: - Frequency

    public func setFrequency(_ hz: UInt64, vfo: VFO) async throws {
        try await withCATTransaction {
            try await withVFOSelected(vfo) { try await setFrequencyInTransaction(hz, vfo: vfo) }
        }
    }

    func setFrequencyInTransaction(_ hz: UInt64, vfo: VFO) async throws {
        // The command always targets the selected VFO; the public
        // `setFrequency` selects `vfo` first (withVFOSelected). This
        // helper writes the selected VFO, for the split path too.
        let tenHzUnits = hz / 10
        let bcd = YaesuBinaryFrame.encodeBCDBigEndian8(tenHzUnits)
        let frame = Data([bcd[0], bcd[1], bcd[2], bcd[3], 0x01])
        try await writeCommandFrame(frame)
        _ = try await readAckByte()
    }

    public func getFrequency(vfo: VFO) async throws -> UInt64 {
        try await withCATTransaction {
            try await withVFOSelected(vfo) { try await getFrequencyInTransaction(vfo: vfo) }
        }
    }

    func getFrequencyInTransaction(vfo: VFO) async throws -> UInt64 {
        let response = try await sendStatusCommand(opcode: 0x03,
                                                    expectedLength: 5)
        // bytes 0-3: BCD-BE frequency in 10-Hz units.
        let tenHzUnits = try YaesuBinaryFrame.decodeBCDBigEndian8(response[0..<4])
        return tenHzUnits * 10
    }

    // MARK: - Mode

    public func setMode(_ mode: Mode, vfo: VFO) async throws {
        try await withCATTransaction {
            try await withVFOSelected(vfo) { try await setModeInTransaction(mode, vfo: vfo) }
        }
    }

    func setModeInTransaction(_ mode: Mode, vfo: VFO) async throws {
        let selector = try Self.modeSelector(for: mode)
        let frame = Data([selector, 0x00, 0x00, 0x00, 0x07])
        try await writeCommandFrame(frame)
        _ = try await readAckByte()
    }

    public func getMode(vfo: VFO) async throws -> Mode {
        try await withCATTransaction {
            try await withVFOSelected(vfo) { try await getModeInTransaction(vfo: vfo) }
        }
    }

    func getModeInTransaction(vfo: VFO) async throws -> Mode {
        let response = try await sendStatusCommand(opcode: 0x03,
                                                    expectedLength: 5)
        // byte 4: mode selector. Bit 7 = narrow flag; bits 0-6 = mode.
        let selector = response[4] & 0x7F
        return try Self.mode(fromSelector: selector, narrow: response[4] & 0x80 != 0)
    }

    // MARK: - PTT

    public func setPTT(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await setPTTInTransaction(enabled)
        }
    }

    func setPTTInTransaction(_ enabled: Bool) async throws {
        let opcode: UInt8 = enabled ? 0x08 : 0x88
        let frame = Data([0x00, 0x00, 0x00, 0x00, opcode])
        try await writeCommandFrame(frame)
        _ = try await readAckByte()
    }

    public func getPTT() async throws -> Bool {
        try await withCATTransaction {
            try await getPTTInTransaction()
        }
    }

    func getPTTInTransaction() async throws -> Bool {
        let response = try await sendStatusCommand(opcode: 0xF7,
                                                    expectedLength: 1)
        // 0xFF = not transmitting; anything else = transmitting.
        return response[0] != 0xFF
    }

    // MARK: - VFO

    /// Selects VFO A or B: reads the selected VFO and sends the toggle
    /// (`00 00 00 00 81`) when it differs, as Hamlib `ft817_set_vfo` /
    /// `ft857_set_vfo` do. `.main` is VFO A and `.sub` VFO B.
    ///
    /// - Parameter vfo: The VFO to select.
    /// - Throws: `RigError.unsupportedOperation` on the FT-897, which has no
    ///   CAT VFO read (Hamlib registers no `set_vfo`, `ft897.c:373`); a
    ///   transport error or `RigError.timeout`.
    public func selectVFO(_ vfo: VFO) async throws {
        try await withCATTransaction {
            try await selectVFOInTransaction(vfo)
        }
    }

    // MARK: - SupportsSignalStrength

    public func getSignalStrength() async throws -> SignalStrength {
        try await withCATTransaction {
            try await getSignalStrengthInTransaction()
        }
    }

    func getSignalStrengthInTransaction() async throws -> SignalStrength {
        // Get RX status = opcode 0xE7; byte 0 low nibble = S-meter
        // in 0-9 units (>9 = over S9). Cross-checked against Hamlib
        // `ft817_get_level()` for RIG_LEVEL_STRENGTH.
        let response = try await sendStatusCommand(opcode: 0xE7,
                                                    expectedLength: 1)
        let sMeter = Int(response[0] & 0x0F)
        // FT-817 reports S-units only; no dB-over-S9 resolution on
        // this hardware. Pass the raw byte through so downstream can
        // inspect if needed.
        return SignalStrength(sUnits: sMeter, raw: Int(response[0]))
    }

    // MARK: - Wire helpers

    /// Writes a 5-byte command frame after flushing any pending input.
    ///
    /// **Why flush before every write:** the FT-817 family's CAT
    /// protocol has no framing, no checksum, and no way to distinguish
    /// a delayed byte from a valid response.  If a previous set-command
    /// ACK arrived after our `responseTimeout` (say the OS scheduler
    /// stalled ~1.1s and we gave up at 1.0s), the late ACK byte stays
    /// queued in the OS serial input buffer.  The next `readExact` on
    /// the following command then reads that stale byte first — turning
    /// e.g. a valid `[0x14, 0x50, 0x00, 0x00, 0x08]` freq+mode reply
    /// into `[ACK, 0x14, 0x50, 0x00, 0x00]` where BCD decode sees `0x14`
    /// as digits 1,4 (fine) but the whole frame is off by one and the
    /// mode byte reads as pure junk.  Downstream this throws
    /// `RigError.invalidResponse` — the "Command Failed: Received
    /// invalid response from radio" the user sees in the picker.
    ///
    /// Hamlib solves this the same way: `rig_flush(rp)` is called
    /// before every command write in `rigs/yaesu/ft817.c` (lines 793,
    /// 1422).  releases#49 on macwinlink-releases.
    func writeCommandFrame(_ frame: Data) async throws {
        try await transport.flush()
        try await transport.write(frame)
    }

    /// Sends a 5-byte status query and reads the expected fixed-length
    /// response. Used for get-freq/mode (5-byte response, opcode 0x03),
    /// get-TX-status (1-byte, opcode 0xF7), and get-RX-status (1-byte,
    /// opcode 0xE7).
    ///
    /// Status commands do **not** consume an ACK byte — the response
    /// itself is the acknowledgement.
    ///
    /// Uses ``SerialTransport/readExact(count:timeout:)`` so that low-
    /// baud transports (4800 baud on FT-857/897) can accumulate the
    /// response across multiple OS reads — a single ~2 ms `Darwin.read`
    /// commonly returns 1–3 bytes of a 5-byte frame at that speed.
    func sendStatusCommand(opcode: UInt8,
                                    expectedLength: Int) async throws -> Data {
        let frame = Data([0x00, 0x00, 0x00, 0x00, opcode])
        try await writeCommandFrame(frame)
        return try await transport.readExact(count: expectedLength,
                                             timeout: responseTimeout)
    }

    /// Reads the 1-byte ACK that terminates every set command.
    ///
    /// Returns the raw byte for callers that want to validate a
    /// rejection code. Hamlib's `ft817_read_ack()` note that
    /// non-zero ACKs are "not documented — none observed"; we
    /// accept any byte as success.
    @discardableResult
    func readAckByte() async throws -> UInt8 {
        let response = try await transport.readExact(count: 1,
                                                     timeout: responseTimeout)
        return response[response.startIndex]
    }

    // MARK: - Mode encoding

    /// Maps a Swift `Mode` value to the FT-817-family mode selector
    /// byte. Cross-checked against Hamlib `rigs/yaesu/ft817.c` command
    /// table entries `mode set main LSB` through `mode set main PKT`
    /// (lines 183-192).
    ///
    /// **Note on the DATA family:** the FT-817 family's CAT protocol
    /// has two data selectors. `0x0A` is **DIG** — the SSB-based
    /// digital mode whose sideband comes from the radio's DIG MODE
    /// menu (USER-U / USER-L / RTTY / PSK). `0x0C` is **PKT** — FM
    /// packet (1200/9600 bps). Hamlib routes `RIG_MODE_PKTUSB` and
    /// `RIG_MODE_PKTLSB` to DIG (`rigs/yaesu/ft817.c:1547-1598`,
    /// `ft857.c:1205-1250`) and only `RIG_MODE_PKTFM` to PKT
    /// (`ft817.c:1624-1626`); readback mirrors that (`ft817.c:962-983`,
    /// `ft857.c:790-809`).
    ///
    /// Hamlib additionally writes the DIG MODE EEPROM byte (FT-817
    /// `0x65`, FT-857 `0x78`, upstream `65ce74ca`) so USB vs LSB is
    /// deterministic. We deliberately do not write EEPROM yet: the
    /// sideband follows the operator's DIG MODE menu setting (USER-U
    /// is the usual choice for VARA HF / FT8). The inverse
    /// ``mode(fromSelector:narrow:)`` therefore reports `0x0A` as
    /// `.dataUSB`.
    internal static func modeSelector(for mode: Mode) throws -> UInt8 {
        switch mode {
        case .lsb:      return 0x00
        case .usb:      return 0x01
        case .cw:       return 0x02
        case .cwR:      return 0x03
        case .am:       return 0x04
        case .fm:       return 0x08
        case .fmN:      return 0x88
        case .dataUSB, .dataLSB:
            // DIG (0x0A), not PKT. Pre-v1.2.17 these sent 0x0C, which
            // puts the radio in FM packet — wrong for VARA HF / FT8.
            // Matches ft817.c:1547-1598 and ft857.c:1205-1250.
            return 0x0A
        case .dataFM:
            // PKT (0x0C) — FM packet, per ft817.c:1624-1626.
            return 0x0C
        default:
            throw RigError.unsupportedOperation(
                "Mode \(mode.rawValue) not supported by FT-817-family CAT"
            )
        }
    }

    /// Inverse of ``modeSelector(for:)``. Maps a selector byte back to
    /// a Swift `Mode`.
    ///
    /// - Parameter selector: The low 7 bits of the mode byte returned
    ///   by opcode `0x03`.
    /// - Parameter narrow: `true` if the narrow-mode bit (bit 7) is
    ///   set. Only meaningful for FM.
    internal static func mode(fromSelector selector: UInt8, narrow: Bool) throws -> Mode {
        switch selector {
        case 0x00: return .lsb
        case 0x01: return .usb
        case 0x02: return .cw
        case 0x03: return .cwR
        case 0x04: return .am
        case 0x08: return narrow ? .fmN : .fm
        case 0x0A: return .dataUSB   // DIG — collapsed to DATA-USB
        case 0x0C: return .dataFM    // PKT — FM packet (ft817.c:981-983)
        default:
            throw RigError.invalidResponse
        }
    }
}
