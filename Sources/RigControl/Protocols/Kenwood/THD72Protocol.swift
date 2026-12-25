import Foundation

/// Actor implementing the Kenwood TH-D72 / TH-D72A CAT protocol.
///
/// The TH-D72 uses a CR-terminated (`\r`) command set that differs substantially
/// from the semicolon-based Kenwood CAT used by HF transceivers. Key differences:
///
/// - Frequency and mode are packed into a single `FO <vfo>` response string rather
///   than accessed via separate `FA`/`FB`/`MD` commands.
/// - VFO selection uses `BC 0` / `BC 1` rather than `FR0` / `FR1`.
/// - RF power is discrete: 0 = High (5 W), 1 = Mid (500 mW), 2 = Low (50 mW).
/// - PTT uses `TX` / `RX` (no trailing digit).
///
/// ## FO string layout (52 printable chars + CR)
/// ```
/// FO 0,0145000000,0,0,0,0,0,00,00,000,0000000,0,000000000
///    ^ ^          ^ ^ ^ ^ ^ ^  ^  ^   ^       ^ ^
///    | |          | | | | | |  |  |   |       | repeater offset (8 digits)
///    | |          | | | | | |  |  |   DCS index (3 digits)
///    | |          | | | | | |  |  CTCSS SQL index (2 digits)
///    | |          | | | | | |  CTCSS tone index (2 digits)
///    | |          | | | | | repeater shift (0=none,1=+,2=-)
///    | |          | | | | DCS on/off
///    | |          | | | CTCSS SQL on/off
///    | |          | | CTCSS tone on/off
///    | |          | tuning step index
///    | |          frequency (10 digits, Hz)
///    | VFO (0=A, 1=B)
/// ```
/// Mode is the final field: 0 = FM, 1 = FM-N, 2 = AM.
public actor THD72Protocol:
    CATProtocol,
    SupportsPower,
    SupportsSplit,
    SupportsSignalStrength,
    SupportsDCD
{

    public let transport: any SerialTransport

    let transactionGate = CATTransactionGate()
    public let capabilities: RigCapabilities

    /// Which specific TH-family radio is on the other end. Different
    /// members of the TH family use the same overall FO-string protocol
    /// but with different field offsets and response lengths.
    ///
    /// The FO layouts are cross-referenced against Hamlib's per-radio
    /// backends. See ``Family`` for the specific offsets each variant
    /// uses.
    public let family: Family

    /// `true` for the TH-D75, which shares ``Family/thd74`` with the TH-D74 but alone
    /// has a native channel write (`thd74_set_channel`, thd74.c:2148).
    public let isTHD75: Bool

    /// Band last selected with `BC`; Hamlib's thd72_vfoc / thd74_vfoc
    /// resolve the current VFO from this cached selection.
    var selectedBand: VFO = .a

    let responseTimeout: TimeInterval = 2.0

    /// CR terminator used by TH-series Kenwood handhelds (EOM_TH in Hamlib).
    static let terminator: UInt8 = 0x0D  // '\r'

    /// Which TH-family radio this protocol instance is driving.
    ///
    /// All TH-family radios use CR-terminated commands and an
    /// `FO`-string protocol where frequency, mode, and other radio
    /// state are packed into a fixed-position ASCII response. What
    /// varies between family members:
    ///
    /// - **Response length** — TH-D72's FO response is 53 bytes;
    ///   TH-D74's is 72 bytes.
    /// - **Mode field position** — TH-D72 puts mode at character 51;
    ///   TH-D74 puts it at character 31.
    ///
    /// The frequency field (10 ASCII digits at characters 5-14) and
    /// PTT commands (`TX` / `RX`) and VFO selection (`BC 0` / `BC 1`)
    /// are identical across the family, so those don't need to vary
    /// per-variant.
    public enum Family: Sendable {

        /// TH-D72 / TH-D72A. FO response = 53 bytes, mode at 51.
        /// Cross-checked against Hamlib `rigs/kenwood/thd72.c`.
        case thd72

        /// TH-D74. FO response = 72 bytes, mode at 31. Cross-checked
        /// against Hamlib `rigs/kenwood/thd74.c` line 274 (72-byte
        /// buffer) and line 537 (mode at position 31).
        ///
        /// TH-D75 (2023) uses the TH-D74's CAT command set per the
        /// Kenwood service documentation — the same case drives both.
        case thd74

        /// Character offset at which the mode selector lives in the
        /// FO response.
        internal var modeCharOffset: Int {
            switch self {
            case .thd72: return 51
            case .thd74: return 31
            }
        }

        /// Minimum length required for a valid FO response. Used to
        /// guard the parser against truncated reads.
        internal var minimumResponseLength: Int {
            switch self {
            case .thd72: return 52
            case .thd74: return 32
            }
        }
    }

    /// Creates a TH-D72/TH-D72A protocol instance.
    ///
    /// - Parameters:
    ///   - transport: Serial transport (typically the radio's
    ///     virtual COM port over USB).
    ///   - capabilities: Capability set; usually
    ///     ``RadioCapabilitiesDatabase/Kenwood/thd72A``.
    ///   - family: Which TH-family variant to use. Defaults to
    ///     ``Family/thd72`` for source-compatibility with the
    ///     original single-variant init.
    ///   - isTHD75: `true` only for the TH-D75 (see ``isTHD75``).
    public init(
        transport: any SerialTransport,
        capabilities: RigCapabilities,
        family: Family = .thd72,
        isTHD75: Bool = false
    ) {
        self.isTHD75 = isTHD75
        self.transport = transport
        self.capabilities = capabilities
        self.family = family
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

    public func disconnect() async {
        await transactionGate.acquire()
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
        var info = try await fetchFOString(vfo: vfo)
        let hz = family == .thd74 ? Self.thd74RoundedToStep(hz, record: info) : hz
        // Frequency occupies characters 5–14 (10 digits) in the FO string
        let freqString = String(format: "%010llu", hz)
        let chars = Array(info)
        guard chars.count >= 15 else { throw RigError.invalidResponse }
        var mutChars = chars
        for (i, c) in freqString.enumerated() {
            mutChars[5 + i] = c
        }
        info = String(mutChars)
        try await sendFOString(info)
    }

    public func getFrequency(vfo: VFO) async throws -> UInt64 {
        try await withCATTransaction {
            try await getFrequencyInTransaction(vfo: vfo)
        }
    }

    func getFrequencyInTransaction(vfo: VFO) async throws -> UInt64 {
        let info = try await fetchFOString(vfo: vfo)
        return try parseFrequency(from: info)
    }

    // MARK: - Mode Control

    public func setMode(_ mode: Mode, vfo: VFO) async throws {
        try await withCATTransaction {
            try await setModeInTransaction(mode, vfo: vfo)
        }
    }

    func setModeInTransaction(_ mode: Mode, vfo: VFO) async throws {
        if family == .thd74 {
            let modeIndex = try modeToTHD74Index(mode)
            let vfoChar = vfoCharacter(vfo)
            try await sendCommand("MD \(vfoChar),\(modeIndex)")
            _ = try await receiveResponse()
            return
        }

        let modeIndex = try modeToTHD72Index(mode)
        var info = try await fetchFOString(vfo: vfo)
        let offset = family.modeCharOffset
        let minLen = family.minimumResponseLength
        guard info.count >= minLen else { throw RigError.invalidResponse }
        var chars = Array(info)
        chars[offset] = Character(String(modeIndex))
        info = String(chars)
        try await sendFOString(info)
    }

    public func getMode(vfo: VFO) async throws -> Mode {
        try await withCATTransaction {
            try await getModeInTransaction(vfo: vfo)
        }
    }

    func getModeInTransaction(vfo: VFO) async throws -> Mode {
        if family == .thd74 {
            let vfoChar = vfoCharacter(vfo)
            try await sendCommand("MD \(vfoChar)")
            let response = try await receiveResponse()
            let fields = response.split(separator: " ", maxSplits: 1)
            guard fields.count == 2, fields[0] == "MD" else { throw RigError.invalidResponse }
            let values = fields[1].split(separator: ",")
            guard values.count == 2, values[0] == Substring(vfoChar),
                  let index = Int(values[1]) else {
                throw RigError.invalidResponse
            }
            return try modeFromTHD74Index(index)
        }

        let info = try await fetchFOString(vfo: vfo)
        return try parseMode(from: info)
    }

    // MARK: - PTT Control

    public func setPTT(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await setPTTInTransaction(enabled)
        }
    }

    func setPTTInTransaction(_ enabled: Bool) async throws {
        if enabled && family == .thd72 {
            // TH-D72: band A first, as thd72_set_ptt (thd72.c:193-216). The TH-D74/D75
            // send `TX` / `RX` alone (thd74_set_ptt, thd74.c:1009-1028 at ba5c3640c).
            try await sendCommand("BC 0")
            _ = try await receiveResponse()
        }
        // Divergence: no `BC` before `RX`. Hamlib sends it on unkey too, but
        // the radio refuses a band change while it transmits (`N`, seen on
        // the bench 2026-12-10), and the unkey does not need one.
        try await sendCommand(enabled ? "TX" : "RX")
        // The radio answers `TX 0` / `RX`; read it so it is not left behind.
        try await readKenwoodPTTAck(enabled: enabled) { try await receiveResponse() }
    }

    public func getPTT() async throws -> Bool {
        try await withCATTransaction {
            try await getPTTInTransaction()
        }
    }

    func getPTTInTransaction() async throws -> Bool {
        // The TH-D72 has no query command for TX state; return false conservatively.
        return false
    }

    // MARK: - VFO Control

    public func selectVFO(_ vfo: VFO) async throws {
        try await withCATTransaction {
            try await selectVFOInTransaction(vfo)
        }
    }

    func selectVFOInTransaction(_ vfo: VFO) async throws {
        let cmd: String
        switch vfo {
        case .a, .main: cmd = "BC 0"
        case .b, .sub:  cmd = "BC 1"
        }
        try await sendCommand(cmd)
        _ = try await receiveResponse()
        selectedBand = vfo == .b || vfo == .sub ? .b : .a
    }

    // MARK: - Power Control

    /// Sets RF power output.
    ///
    /// The TH-D72 has three discrete power levels; `level` is
    /// interpreted as watts (PowerUnits.watts) and quantised:
    /// - High  (5 W)    — `level > 1`
    /// - Mid   (500 mW) — `level > 0` and `level ≤ 1`
    /// - Low   (50 mW)  — `level == 0`
    ///
    /// This matches the threshold logic Hamlib uses for this radio.
    public func setPower(_ level: Int) async throws {
        try await withCATTransaction {
            try await setPowerInTransaction(level)
        }
    }

    func setPowerInTransaction(_ level: Int) async throws {
        guard capabilities.powerControl else {
            throw RigError.unsupportedOperation("Power control not supported")
        }
        // Threshold mapping mirrors Hamlib thd72_set_level RFPOWER:
        //   val.f <= 0.01 → step 2 (50 mW)
        //   val.f <= 0.10 → step 1 (500 mW)
        //   else          → step 0 (5 W)
        let step: Int
        if level == 0 {
            step = 2
        } else if level <= 1 {
            step = 1
        } else {
            step = 0
        }
        try await sendCommand("PC 0,\(step)")
        _ = try await receiveResponse()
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
        try await sendCommand("PC 0")
        let response = try await receiveResponse()
        // Response: "PC 0,n" where n is 0=5W, 1=500mW, 2=50mW
        guard response.hasPrefix("PC "), response.count >= 6 else {
            throw RigError.invalidResponse
        }
        let parts = response.dropFirst(3).split(separator: ",")
        guard parts.count == 2, let level = Int(parts[1]) else {
            throw RigError.invalidResponse
        }
        switch level {
        case 0: return 5
        case 1: return 1   // report as 1W (closest integer to 500 mW)
        case 2: return 0   // report as 0W (closest integer to 50 mW)
        default: throw RigError.invalidResponse
        }
    }

    // MARK: - Split

    public func setSplit(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await setSplitInTransaction(enabled)
        }
    }

    func setSplitInTransaction(_ enabled: Bool) async throws {
        guard capabilities.hasSplit else {
            throw RigError.unsupportedOperation("Split operation not supported")
        }
        if enabled {
            // Put both bands in VFO mode and select VFO-B as TX
            try await sendCommand("VMC 0,0")
            _ = try await receiveResponse()
            try await sendCommand("VMC 1,0")
            _ = try await receiveResponse()
            try await sendCommand("BC 1")
            _ = try await receiveResponse()
        } else {
            try await sendCommand("BC 0")
            _ = try await receiveResponse()
        }
    }

    public func getSplit() async throws -> Bool {
        try await withCATTransaction {
            try await getSplitInTransaction()
        }
    }

    func getSplitInTransaction() async throws -> Bool {
        guard capabilities.hasSplit else {
            throw RigError.unsupportedOperation("Split operation not supported")
        }
        try await sendCommand("BC")
        let response = try await receiveResponse()
        // Response: "BC n,m" — rx VFO, tx VFO; split if they differ
        guard response.hasPrefix("BC "), response.count >= 6 else {
            throw RigError.invalidResponse
        }
        let parts = response.dropFirst(3).split(separator: ",")
        guard parts.count == 2 else { throw RigError.invalidResponse }
        return parts[0] != parts[1]
    }

    // MARK: - Signal Strength

    public func getSignalStrength() async throws -> SignalStrength {
        try await withCATTransaction {
            try await getSignalStrengthInTransaction()
        }
    }

    func getSignalStrengthInTransaction() async throws -> SignalStrength {
        if isTHD75 {
            // `thd75_get_level` RAWSTR (thd74.c:1467): `SM <band>` answers `SM <band>,<0-5>`
            // (`thd75_parse_band_digit`, thd74.c:1031). Hamlib exposes only the raw 0-5
            // meter (no `str_cal`), so the S-unit count is a display approximation.
            let band = selectedBand == .b ? 1 : 0
            try await sendCommand("SM \(band)")
            let reply = try await receiveResponse()
            let prefix = "SM \(band),"
            guard reply.hasPrefix(prefix), reply.count == prefix.count + 1,
                  let bars = reply.last?.wholeNumberValue, (0...5).contains(bars) else {
                throw RigError.invalidResponse
            }
            return SignalStrength(sUnits: Int((Double(bars) * 9 / 5).rounded()), raw: bars)
        }
        // The TH-D72 / TH-D72A does NOT expose a numeric S-meter
        // via CAT. Real-hardware testing on 2026-05-29 (and Hamlib
        // `rigs/kenwood/thd72.c` — `THD72_LEVEL_ALL` includes only
        // RFPOWER, SQL, BALANCE, VOXGAIN, VOXDELAY) confirm this.
        //
        // The radio provides:
        //   - `BY <band>` → returns `BY n,m` where m is a 0/1
        //     busy flag (squelch state), not a signal level.
        //   - No `SM` command at all (replies `?`).
        //
        // For richer signal info you'd need to read the TNC data
        // stream or the front-panel S-meter LCD, neither of which
        // is in the PC CAT surface. Throw `.unsupportedOperation`
        // so callers can degrade gracefully.
        throw RigError.unsupportedOperation(
            "TH-D72 does not expose a numeric S-meter via CAT; only the busy flag (`BY`) is available, which is not a signal-strength reading."
        )
    }

    /// Reads the TH-D72's per-band busy / squelch indicator.
    ///
    /// Wire command: `BY 0` (Band A) or `BY 1` (Band B).
    /// Response shape: `BY n,m` where `m` is `1` when the band is
    /// active (signal above squelch) and `0` when quiet.
    ///
    /// This is the closest TH-D72 equivalent to a signal-strength
    /// query, but it's a single bit — not a scaled S-units value.
    public func getBusy(vfo: VFO) async throws -> Bool {
        try await withCATTransaction {
            try await getBusyInTransaction(vfo: vfo)
        }
    }

    /// Reads the selected band's busy flag as DCD receive status.
    /// - Parameter vfo: A/Main for band A, B/Sub for band B.
    /// - Returns: True when the selected band reports carrier/squelch open.
    /// - Throws: A transport error or malformed/rejected response error.
    public func getDCD(vfo: VFO) async throws -> Bool {
        try await withCATTransaction {
            try await getBusyInTransaction(vfo: vfo)
        }
    }

    func getBusyInTransaction(vfo: VFO) async throws -> Bool {
        let bandChar = vfoCharacter(vfo)
        try await sendCommand("BY \(bandChar)")
        // The TH-D72 may have buffered APRS / NMEA lines preceding
        // our BY reply. Read up to a few lines until we see the
        // actual `BY n,m` frame.
        for _ in 0..<32 {
            let response = try await receiveResponse()
            if response == "?" || response == "N" {
                throw RigError.commandFailed("Radio rejected BY \(bandChar)")
            }
            let prefix = "BY \(bandChar),"
            if response.hasPrefix(prefix) {
                // Hamlib th.c:1850-1872 and thd74.c:1536-1565 accept
                // a single 0/1 status digit; never treat arbitrary numbers
                // or trailing garbage as an asserted carrier indication.
                switch response.dropFirst(prefix.count) {
                case "0": return false
                case "1": return true
                default: throw RigError.invalidResponse
                }
            }
        }
        throw RigError.invalidResponse
    }
}
