import Foundation

/// CAT protocol implementation for Ten-Tec legacy radios (Jupiter TT-538, Pegasus TT-550).
///
/// The Jupiter uses its native `*` and `?` command family. The other
/// legacy models use CR-terminated commands and often lack queries.
///
/// ## Pegasus and RX-320 Command Format
/// ```
/// M<mode_char>\r                  — Set mode
/// N<CTF hi><CTF lo><FTF hi><FTF lo><BTF hi><BTF lo>\r
///                                 — Set VFO A frequency (6 binary bytes)
/// W<filter_byte>\r                — Set filter
/// X\r                             — Query signal strength (returns 3 bytes)
/// ?\r                             — Query firmware version
/// ```
///
/// ## Mode Codes
/// ```
/// '0' = AM   '1' = USB   '2' = LSB   '3' = CW   '4' = FM
/// ```
///
/// ## Frequency Encoding — Ten-Tec Tuning Factors
///
/// The `N` command payload is *not* ASCII digits — it is three 16-bit
/// big-endian tuning factors (CTF, FTF, BTF) computed from the desired
/// frequency, current mode, filter width, PBT offset, and (for CW) BFO.
///
/// Formulas (Hamlib `rigs/tentec/tentec.c::tentec_tuning_factor_calc`):
/// ```
/// fcor       = (mode == CW) ? 0 : (width / 2) + 200
/// mcor       = ±1 for LSB/USB/CW, 0 for AM/FM
/// cwbfo      = (mode == CW) ? priv->cwbfo : 0
/// adjtfreq   = freq_hz - 1250 + mcor * (fcor + pbt)
/// CTF        = (adjtfreq / 2500) + 18000
/// FTF        = floor((adjtfreq mod 2500) * 5.46)
/// BTF        = floor((fcor + pbt + cwbfo + 8000) * 2.73)
/// ```
///
/// Pre-fix code sent a 6-byte zero-padded ASCII decimal string — the
/// legacy receiver firmware doesn't understand that format, so
/// the radio ignored every frequency set. This implementation ports
/// the Hamlib tuning-factor calculation directly.
///
/// Reference: Hamlib `rigs/tentec/tentec.c:181` and `rigs/tentec/tentec.c:228`.
public actor TenTecLegacyProtocol:
    CATProtocol,
    SupportsSignalStrength,
    SupportsTXMeters
{
    public let transport: any SerialTransport

    let transactionGate = CATTransactionGate()
    public let capabilities: RigCapabilities
    let supportsLocalTuningStep: Bool
    let isJupiter: Bool
    var localTuningStep = 100

    // Pegasus and RX-320 have no query for these controls; successful writes are cached.
    var cachedHamlibLevels: [HamlibLevel: Double] = [:]
    var cachedPegasusVOX = false
    var cachedPegasusANF = false
    var cachedPegasusNR = false

    /// Command terminator (CR = 0x0D)
    static let cr: UInt8 = 0x0D

    /// Response timeout
    let responseTimeout: TimeInterval = 2.0

    /// Cached current frequency (legacy protocol has no reliable get-frequency query)
    private var cachedFrequency: UInt64 = 14_000_000

    /// Cached current mode — required to compute the tuning factors.
    private var cachedMode: Mode = .usb

    /// Current filter width in Hz. Defaults match Hamlib's
    /// `tentec_init` (`priv->width = kHz(6)` for AM start-up state).
    private var currentWidthHz: Int = 2400

    /// Passband tuning offset in Hz. Defaults to 0 like Hamlib.
    private var passbandTuningHz: Int = 0

    /// CW BFO offset in Hz. Defaults to 1000 like Hamlib's `tentec_init`.
    private var cwBFOHz: Int = 1000

    /// Creates a legacy Ten-Tec protocol instance (Jupiter, Pegasus).
    ///
    /// - Parameters:
    ///   - transport: Serial transport to communicate over.
    ///   - capabilities: Capability set for the chosen model.
    ///   - supportsLocalTuningStep: Enables Pegasus's local software increment, matching Hamlib TT-550.
    ///   - isJupiter: Selects the Jupiter's native command family.
    public init(transport: any SerialTransport, capabilities: RigCapabilities, supportsLocalTuningStep: Bool = false, isJupiter: Bool = false) {
        self.transport = transport
        self.capabilities = capabilities
        self.supportsLocalTuningStep = supportsLocalTuningStep
        self.isJupiter = isJupiter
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

    /// Sets a frequency.
    ///
    /// Jupiter: `*A` / `*B` plus four big-endian bytes, VFO A or B
    /// (`.main` / `.sub` alike), as Hamlib `tt538_set_freq`. Pegasus and the
    /// other legacy models have one receive frequency, written with Ten-Tec's
    /// tuning-factor encoding whatever `vfo` is, as Hamlib `tt550_set_freq`
    /// (tt550.c:511, upstream `ba5c3640c`).
    public func setFrequency(_ hz: UInt64, vfo: VFO) async throws {
        try await withCATTransaction {
            try await setFrequencyInTransaction(hz, vfo: vfo)
        }
    }

    func setFrequencyInTransaction(_ hz: UInt64, vfo: VFO) async throws {
        if isJupiter {
            try await setJupiterFrequencyInTransaction(hz, vfo: vfo)
            return
        }
        let (ctf, ftf, btf) = Self.tuningFactors(
            freqHz: Int(hz),
            mode: cachedMode,
            widthHz: currentWidthHz,
            pbtHz: passbandTuningHz,
            cwBFOHz: cwBFOHz
        )

        var bytes: [UInt8] = [0x4E] // 'N'
        bytes.append(UInt8(truncatingIfNeeded: ctf >> 8))
        bytes.append(UInt8(truncatingIfNeeded: ctf & 0xFF))
        bytes.append(UInt8(truncatingIfNeeded: ftf >> 8))
        bytes.append(UInt8(truncatingIfNeeded: ftf & 0xFF))
        bytes.append(UInt8(truncatingIfNeeded: btf >> 8))
        bytes.append(UInt8(truncatingIfNeeded: btf & 0xFF))
        bytes.append(Self.cr)

        try await writeCommand(Data(bytes))
        cachedFrequency = hz
        // Legacy protocol does not respond to set commands
    }

    /// Hamlib's `.retry` for the TT-538 (jupiter.c:148 at ba5c3640c).
    static let jupiterSetFrequencyRetries = 3

    /// Jupiter `*A` / `*B`, then `?A` / `?B` until the radio reads back the
    /// frequency, as Hamlib `tt538_set_freq` (jupiter.c:445-476 at
    /// ba5c3640c): up to `retry + 1` = 4 writes, no delay between them. A
    /// failed write is retried (the `continue` re-tests the loop condition)
    /// and its error is thrown once the retries run out; a failed read-back
    /// is thrown at once. A frequency still different after the last try is
    /// not an error: Hamlib returns the read-back's `RIG_OK`.
    ///
    /// Each write is preceded by an input flush, as in Hamlib's
    /// `tentec_transaction` (tentec.c:65; see `writeCommand(_:flushingInput:)`).
    private func setJupiterFrequencyInTransaction(_ hz: UInt64, vfo: VFO) async throws {
        guard let value = UInt32(exactly: hz) else { throw RigError.invalidParameter("Unsupported Jupiter frequency") }
        let code = Self.jupiterVFOCode(vfo)
        let command = Data([0x2A, code, UInt8(truncatingIfNeeded: value >> 24), UInt8(truncatingIfNeeded: value >> 16),
                            UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value), Self.cr])
        var readBack: UInt64?
        for attempt in 0...Self.jupiterSetFrequencyRetries {
            do {
                try await writeCommand(command)
            } catch let error as RigError {
                if attempt == Self.jupiterSetFrequencyRetries { throw error }
                continue
            }
            let current = try await getFrequencyInTransaction(vfo: vfo)
            readBack = current
            if current == hz { break }
        }
        if code == 0x41, let readBack { cachedFrequency = readBack }
    }

    /// Ports Hamlib `tentec_tuning_factor_calc` (rigs/tentec/tentec.c:181).
    ///
    /// - Returns: `(ctf, ftf, btf)` — three 16-bit tuning factors that
    ///   the `N` command sends to the radio as big-endian bytes.
    /// - Note: Exposed `internal static` so unit tests can pin the byte
    ///   patterns against Hamlib without going through the actor.
    internal static func tuningFactors(
        freqHz: Int,
        mode: Mode,
        widthHz: Int,
        pbtHz: Int,
        cwBFOHz: Int
    ) -> (ctf: Int, ftf: Int, btf: Int) {
        let mcor: Int
        var fcor: Int = (widthHz / 2) + 200
        var cwbfoLocal: Int = 0

        switch mode {
        case .am, .fm:
            mcor = 0
        case .cw, .cwR:
            mcor = -1
            cwbfoLocal = cwBFOHz
            fcor = 0
        case .lsb:
            mcor = -1
        case .usb:
            mcor = 1
        default:
            // Unsupported modes fall back to USB semantics — matches
            // Hamlib's `default: mcor = 1` branch (tentec.c:211).
            mcor = 1
        }

        let adjtfreq = freqHz - 1250 + mcor * (fcor + pbtHz)

        // C truncates toward zero; Swift's `/` on Int also truncates
        // toward zero, so this matches Hamlib exactly for the sign
        // conventions in play.
        let ctf = (adjtfreq / 2500) + 18000
        let ftf = Int(floor(Double(adjtfreq % 2500) * 5.46))
        let btf = Int(floor(Double(fcor + pbtHz + cwbfoLocal + 8000) * 2.73))

        return (ctf, ftf, btf)
    }

    /// Returns the cached frequency (legacy protocol has no reliable frequency query).
    public func getFrequency(vfo: VFO) async throws -> UInt64 {
        try await withCATTransaction {
            try await getFrequencyInTransaction(vfo: vfo)
        }
    }

    func getFrequencyInTransaction(vfo: VFO) async throws -> UInt64 {
        if isJupiter {
            // `?A` / `?B`; the reply echoes the VFO letter (tt538_get_freq).
            let code = Self.jupiterVFOCode(vfo)
            try await writeCommand(Data([0x3F, code, Self.cr]))
            let reply = [UInt8](try await transport.readExact(count: 6, timeout: responseTimeout))
            guard reply.count == 6, reply[0] == code, reply[5] == Self.cr else { throw RigError.invalidResponse }
            return reply[1...4].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        }
        return cachedFrequency
    }

    // MARK: - Mode Control

    public func setMode(_ mode: Mode, vfo: VFO) async throws {
        try await withCATTransaction {
            try await setModeInTransaction(mode, vfo: vfo)
        }
    }

    func setModeInTransaction(_ mode: Mode, vfo: VFO) async throws {
        guard let modeChar = legacyModeCode(mode) else {
            throw RigError.unsupportedOperation("Mode \(mode) not supported by Ten-Tec legacy protocol")
        }
        if isJupiter {
            // `*M<A mode><B mode>`: keep the other VFO's mode (tt538_set_mode).
            let modes = try await jupiterModesInTransaction()
            if Self.jupiterVFOCode(vfo) == 0x42 {
                try await writeCommand(Data([0x2A, 0x4D, modes[0], modeChar, Self.cr]))
                return
            }
            try await writeCommand(Data([0x2A, 0x4D, modeChar, modes[1], Self.cr]))
            cachedMode = mode
            return
        }
        let bytes: [UInt8] = [0x4D, modeChar, Self.cr]  // 'M', modeChar, CR
        try await writeCommand(Data(bytes))
        cachedMode = mode
    }

    /// Returns the cached mode (legacy protocol has no mode query command).
    public func getMode(vfo: VFO) async throws -> Mode {
        try await withCATTransaction {
            try await getModeInTransaction(vfo: vfo)
        }
    }

    func getModeInTransaction(vfo: VFO) async throws -> Mode {
        if isJupiter {
            let modes = try await jupiterModesInTransaction()
            switch modes[Self.jupiterVFOCode(vfo) == 0x42 ? 1 : 0] {
            case 0x30: return .am
            case 0x31: return .usb
            case 0x32: return .lsb
            case 0x33: return .cw
            case 0x34: return .fm
            default: throw RigError.invalidResponse
            }
        }
        return cachedMode
    }

    /// Jupiter VFO letter: `A` for `.a` / `.main`, `B` for `.b` / `.sub`.
    ///
    /// Hamlib marks the TT-538 frequency- and mode-targetable
    /// (`RIG_TARGETABLE_FREQ | RIG_TARGETABLE_MODE`, jupiter.c:165 at
    /// `ba5c3640c`) and names the VFO in every frequency command
    /// (`which_vfo`, jupiter.c:317-338); mode is one `?M` / `*M` pair for
    /// both VFOs (`tt538_get_mode` jupiter.c:523, `tt538_set_mode` 649). Through v1.6.0 VFO B threw.
    static func jupiterVFOCode(_ vfo: VFO) -> UInt8 {
        (vfo == .b || vfo == .sub) ? 0x42 : 0x41
    }

    private func jupiterModesInTransaction() async throws -> [UInt8] {
        try await writeCommand(Data([0x3F, 0x4D, Self.cr]))
        let reply = [UInt8](try await transport.readExact(count: 4, timeout: responseTimeout))
        guard reply.count == 4, reply[0] == 0x4D, reply[3] == Self.cr,
              (0x30...0x34).contains(reply[1]), (0x30...0x34).contains(reply[2]) else { throw RigError.invalidResponse }
        return [reply[1], reply[2]]
    }

    // MARK: - PTT Control

    public func setPTT(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await setPTTInTransaction(enabled)
        }
    }

    func setPTTInTransaction(_ enabled: Bool) async throws {
        // Jupiter: `Q1` / `Q0`, no reply (tt538_set_ptt, jupiter.c:746).
        if isJupiter {
            try await writeCommand(Data([0x51, enabled ? 0x31 : 0x30, Self.cr]))
            return
        }
        // The other legacy Ten-Tecs use hardware PTT only.
        throw RigError.unsupportedOperation("PTT via CAT not supported on Ten-Tec legacy radios")
    }

    public func getPTT() async throws -> Bool {
        try await withCATTransaction {
            try await getPTTInTransaction()
        }
    }

    func getPTTInTransaction() async throws -> Bool {
        throw RigError.unsupportedOperation("PTT via CAT not supported on Ten-Tec legacy radios")
    }

    // MARK: - VFO Control

    public func selectVFO(_ vfo: VFO) async throws {
        try await withCATTransaction {
            try await selectVFOInTransaction(vfo)
        }
    }

    func selectVFOInTransaction(_ vfo: VFO) async throws {
        // Legacy protocol does not support VFO B switching
    }

    // MARK: - Signal Strength

    public func getSignalStrength() async throws -> SignalStrength {
        try await withCATTransaction {
            try await getSignalStrengthInTransaction()
        }
    }

    func getSignalStrengthInTransaction() async throws -> SignalStrength {
        if isJupiter {
            try await writeCommand(Data([0x3F, 0x53, Self.cr]))
            let reply = [UInt8](try await transport.readExact(count: 6, timeout: responseTimeout))
            guard reply.count == 6, reply[0] == 0x53, reply[5] == Self.cr,
                  reply[1...4].allSatisfy({ (0x30...0x39).contains($0) }),
                  let raw = Int(String(decoding: reply[1...4], as: UTF8.self)) else { throw RigError.invalidResponse }
            return SignalStrength(sUnits: min(raw / 100, 9), overS9: 0, raw: raw)
        }
        if supportsLocalTuningStep {
            return try await pegasusSignalStrength()
        }
        // X\r queries signal strength — returns 3 bytes
        let bytes: [UInt8] = [0x58, Self.cr]  // 'X', CR
        // RX-320 `tentec_get_level` reads through `tentec_transaction` (tentec.c:484), which flushes first.
        try await writeCommand(Data(bytes), flushingInput: true)

        let data = try await transport.readUntil(terminator: Self.cr, timeout: responseTimeout)
        var response = [UInt8](data)
        if response.last == Self.cr { response.removeLast() }

        guard response.count >= 1 else { throw RigError.invalidResponse }
        let raw = Int(response[0])

        // Scale: 0–255 raw, roughly 28 units per S-unit
        let sUnits = min(raw / 28, 9)
        let overS9 = sUnits >= 9 ? min((raw - 252) / 4, 60) : 0
        return SignalStrength(sUnits: sUnits, overS9: overS9, raw: raw)
    }

    /// Pegasus (TT-550) `?S`, as Hamlib `tt550_get_level` `RIG_LEVEL_STRENGTH`
    /// (`tt550.c:1209-1234` at `ba5c3640c`): `tt550_transaction` flushes,
    /// writes `?S\r` and reads six bytes with no stop character (`S`, two
    /// ASCII S-number digits, two binary fraction bytes, CR). Hamlib checks
    /// only the length and scales the second ASCII digit alone,
    /// `(digit - '0') * 6 - 54` dB relative to S9; the same formula is used
    /// here so `l STRENGTH` matches byte for byte. Before this the Pegasus
    /// was sent the RX-320's `X`, which the TT-550 does not document.
    private func pegasusSignalStrength() async throws -> SignalStrength {
        try await writeCommand(Data([0x3F, 0x53, Self.cr]), flushingInput: true)
        let reply = [UInt8](try await transport.readExact(count: 6, timeout: responseTimeout))
        guard reply.count == 6 else { throw RigError.invalidResponse }
        let digit = Int(reply[2]) - 0x30
        return SignalStrength(dBRelativeToS9: digit * 6 - 54, raw: digit)
    }

    // MARK: - Private Helpers

    private func legacyModeCode(_ mode: Mode) -> UInt8? {
        switch mode {
        case .am:   return 0x30  // '0'
        case .usb:  return 0x31  // '1'
        case .lsb:  return 0x32  // '2'
        case .cw:   return 0x33  // '3'
        case .fm:   return 0x34  // '4'
        case .cwR, .rtty, .rttyR, .dataUSB, .dataLSB, .dataFM, .dataFMN, .dataAM,
             .fmN, .wfm, .amN, .c4fm, .dstar, .psk, .pskR, .amSync, .p25, .dpmr, .nxdnVN, .nxdnN, .dcr, .dataUSB2, .dataUSB3, .dataLSB2, .dataLSB3:
            return nil
        }
    }
}
