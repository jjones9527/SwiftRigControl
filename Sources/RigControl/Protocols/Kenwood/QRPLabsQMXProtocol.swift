import Foundation

/// QRP Labs QMX CAT adapter.
///
/// QMX implements a TS-480-compatible subset for frequency, mode, VFO,
/// split, and PTT. Its `PC` and `SW` replies are model-specific physical
/// meter values, so this adapter delegates the shared CAT subset and decodes
/// those two commands exactly as Hamlib's QMX backend does. Mode is one
/// setting shared by both VFOs and is confirmed by `MD` readback; split uses
/// the QMX's whole-VFO `FR0`/`FR1`/`FR2` selector, read back with `SP`, `FR`
/// and `FT` (Hamlib `rigs/kenwood/qmx.c`, upstream master c615128f2).
public actor QRPLabsQMXProtocol: CATProtocol, SupportsSplit, SupportsTXMeters {
    public let transport: any SerialTransport

    let transactionGate = CATTransactionGate()
    public let capabilities: RigCapabilities

    let kenwood: KenwoodProtocol
    private var powerFullScale = 6.0

    /// Creates a QMX adapter over the radio's USB serial transport.
    /// - Parameter transport: Openable transport connected to the QMX CAT port.
    public init(transport: any SerialTransport) {
        self.transport = transport
        self.capabilities = RadioCapabilitiesDatabase.QRPLabs.qmx
        self.kenwood = KenwoodProtocol(
            transport: transport,
            capabilities: RadioCapabilitiesDatabase.QRPLabs.qmx,
            modeStyle: .qmx,
            autoInformation: .qmx
        )
    }

    public func connect() async throws {
        try await withCATTransaction {
            try await connectInTransaction()
        }
    }

    func connectInTransaction() async throws {
        try await kenwood.connect()

        // `qrplabs_qmx_open` turns `AI` off itself, verified with `ID`, and
        // fails the open when that fails (qmx.c:477-481): the QMX answers
        // `ID` as a TS-480, so `kenwood_open` leaves `AI` alone. Through
        // v1.6.0 this `AI0` went out unverified.
        do {
            try await kenwood.sendSetCommand("AI0")
        } catch {
            await kenwood.disconnect()
            throw error
        }

        // Firmware with Menu Manager reports `MM6W` or `MM12W`. Older
        // firmware rejects this optional probe, for which Hamlib uses 6 W.
        if let response = try? await transact("MMDisplay/controls|Pwr/SWR display|Power fullscale"),
           response.hasPrefix("MM"),
           let value = Double(response.dropFirst(2).dropLast(response.hasSuffix("W") ? 1 : 0)),
           value > 0 {
            powerFullScale = value
        }
    }

    public func disconnect() async {
        await transactionGate.acquire()
        await kenwood.disconnect()
        await transactionGate.release()
    }

    public func setFrequency(_ hz: UInt64, vfo: VFO) async throws {
        try await withCATTransaction {
            try await setFrequencyInTransaction(hz, vfo: vfo)
        }
    }

    func setFrequencyInTransaction(_ hz: UInt64, vfo: VFO) async throws {
        try await kenwood.setFrequency(hz, vfo: vfo)
    }

    public func getFrequency(vfo: VFO) async throws -> UInt64 {
        try await withCATTransaction {
            try await getFrequencyInTransaction(vfo: vfo)
        }
    }

    func getFrequencyInTransaction(vfo: VFO) async throws -> UInt64 {
        try await kenwood.getFrequency(vfo: vfo)
    }

    public func setMode(_ mode: Mode, vfo: VFO) async throws {
        try await withCATTransaction {
            try await setModeInTransaction(mode, vfo: vfo)
        }
    }

    func setModeInTransaction(_ mode: Mode, vfo: VFO) async throws {
        // Unsupported modes fail before any write (qmx.c:208-210@c615128f2).
        let code = try KenwoodProtocol.modeCode(for: mode, style: .qmx)
        try await kenwood.setMode(mode, vfo: vfo)
        // Hamlib fa018a65c, qmx.c:236-241@c615128f2: the ID verification
        // can complete even when firmware did not apply MD (e.g. MD5 without
        // AM), so confirm the mode by reading MD back.
        guard try await readModeCode() == KenwoodProtocol.modeCharacter(code) else {
            throw RigError.commandFailed("QMX did not apply MD\(code);")
        }
    }

    public func getMode(vfo: VFO) async throws -> Mode {
        try await withCATTransaction {
            try await getModeInTransaction(vfo: vfo)
        }
    }

    func getModeInTransaction(vfo: VFO) async throws -> Mode {
        // One mode is shared by both VFOs, so `vfo` is not used
        // (qmx.c:281-291@c615128f2). MD8 is SWR tune, not an operating mode:
        // Hamlib cd545fb9f returns -RIG_ENAVAIL for it (qmx.c:170).
        let character = try await readModeCode()
        if character == "8" {
            throw RigError.unsupportedOperation("QMX is in SWR tune (MD8)")
        }
        guard let code = KenwoodProtocol.modeCode(fromCharacter: character) else {
            throw RigError.invalidResponse
        }
        return try KenwoodProtocol.mode(forCode: code, style: .qmx)
    }

    /// Reads the single `MD` digit (qmx.c:164-177@c615128f2).
    private func readModeCode() async throws -> Character {
        let response = try await transact("MD")
        guard response.count == 3, response.hasPrefix("MD"),
              let character = response.last, character.isASCII, character.isNumber else {
            throw RigError.invalidResponse
        }
        return character
    }

    public func setPTT(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await setPTTInTransaction(enabled)
        }
    }

    func setPTTInTransaction(_ enabled: Bool) async throws {
        try await kenwood.setPTT(enabled)
    }
    public func getPTT() async throws -> Bool {
        try await withCATTransaction {
            try await getPTTInTransaction()
        }
    }

    func getPTTInTransaction() async throws -> Bool {
        try await kenwood.getPTT()
    }
    public func selectVFO(_ vfo: VFO) async throws {
        try await withCATTransaction {
            try await selectVFOInTransaction(vfo)
        }
    }

    func selectVFOInTransaction(_ vfo: VFO) async throws {
        try await kenwood.selectVFO(vfo)
    }
    public func setSplit(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await setSplitInTransaction(enabled)
        }
    }

    func setSplitInTransaction(_ enabled: Bool) async throws {
        try await setSelectionSplit(enabled)
    }
    public func getSplit() async throws -> Bool {
        try await withCATTransaction {
            try await getSplitInTransaction()
        }
    }

    func getSplitInTransaction() async throws -> Bool {
        try await readSelection().split
    }

    public func getRFPowerOut() async throws -> MeterReading {
        try await withCATTransaction {
            try await getRFPowerOutInTransaction()
        }
    }

    func getRFPowerOutInTransaction() async throws -> MeterReading {
        let response = try await transact("PC")
        let tenths = try parseMeter(response, prefix: "PC")
        let watts = Double(tenths) / 10.0
        return MeterReading(kind: .rfPower, raw: tenths,
                            normalized: watts / powerFullScale,
                            physicalValue: watts)
    }

    public func getSWR() async throws -> MeterReading {
        try await withCATTransaction {
            try await getSWRInTransaction()
        }
    }

    func getSWRInTransaction() async throws -> MeterReading {
        let response = try await transact("SW")
        let hundredths = try parseMeter(response, prefix: "SW")
        let ratio = Double(hundredths) / 100.0
        return MeterReading(kind: .swr, raw: hundredths,
                            normalized: max(0, min(1, (ratio - 1) / 9)),
                            physicalValue: ratio)
    }

    public func getALC() async throws -> MeterReading {
        try await withCATTransaction {
            try await getALCInTransaction()
        }
    }

    func getALCInTransaction() async throws -> MeterReading {
        throw unsupported("ALC")
    }
    public func getComp() async throws -> MeterReading {
        try await withCATTransaction {
            try await getCompInTransaction()
        }
    }

    func getCompInTransaction() async throws -> MeterReading {
        throw unsupported("compressor")
    }
    public func getVoltage() async throws -> MeterReading {
        try await withCATTransaction {
            try await getVoltageInTransaction()
        }
    }

    func getVoltageInTransaction() async throws -> MeterReading {
        throw unsupported("voltage")
    }
    public func getCurrent() async throws -> MeterReading {
        try await withCATTransaction {
            try await getCurrentInTransaction()
        }
    }

    func getCurrentInTransaction() async throws -> MeterReading {
        throw unsupported("current")
    }

    private func unsupported(_ name: String) -> RigError {
        .unsupportedOperation("QMX does not expose a \(name) meter")
    }

    func transact(_ command: String) async throws -> String {
        // qmx.c sends these through kenwood_transaction, which flushes input
        // before the write (kenwood.c:400-401) and reads past a reply with the
        // wrong prefix (qmx.c `.retry` 3, the default;
        // `KenwoodReplyMatching.swift`). These queries bypass the engine's
        // gate, and with it the engine's per-operation flush.
        if await transport.isOpen { try? await transport.flush() }
        try await kenwood.sendCommand(command)
        return try await kenwood.receiveResponse()
    }

    private func parseMeter(_ response: String, prefix: String) throws -> Int {
        guard response.hasPrefix(prefix) else { throw RigError.invalidResponse }
        let payload = response.dropFirst(prefix.count)
        if payload.isEmpty { return 0 } // QMX is receiving, so no live reading.
        guard let value = Int(payload) else { throw RigError.invalidResponse }
        return value
    }
}
