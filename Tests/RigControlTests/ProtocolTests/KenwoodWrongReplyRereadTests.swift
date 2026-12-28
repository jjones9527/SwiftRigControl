import Foundation
import Testing
@testable import RigControl

/// Hamlib `kenwood_transaction` (ba5c3640c) flushes input before each write
/// (kenwood.c:400-401) and reads past a query reply whose first two
/// characters differ from the command's, up to the backend's `.retry`
/// (kenwood.c:680-707). The stale frames here are queued when the query is
/// written, so they model a late reply arriving after the flush.
@Suite struct KenwoodWrongReplyRereadTests {
    private static let frequency = "FA00014074000;"

    // MARK: - Kenwood HF

    @Test(arguments: [RadioDefinition.Kenwood.ts590SG, .Kenwood.ts890S, .Kenwood.ts990S, .Flex.flex6000])
    func kenwoodQueryReadsPastAStaleReply(definition: RadioDefinition) async throws {
        let transport = ScriptedReplyTransport(["FA;": ["ID023;", Self.frequency]])
        let radio = try await open(definition, transport)
        #expect(try await radio.getFrequency(vfo: .a) == 14_074_000)
        // Read again, not written again (kenwood.c:703).
        #expect(await transport.operations == ["flush", "FA;"])
        #expect(await transport.pendingReplyCount == 0)
    }

    /// `.retry`: TS-890S 1 (ts890s.c:558), TS-590SG 3 (ts590.c:2187),
    /// TS-990S 10 (ts990s.c:156), Flex 6000 13 (flex6xxx.c:1361).
    @Test(arguments: [(RadioDefinition.Kenwood.ts890S, 1), (.Kenwood.ts590SG, 3),
                      (.Kenwood.ts990S, 10), (.Flex.flex6000, 13)])
    func kenwoodQueryFailsAfterTheBackendRetryCount(definition: RadioDefinition, retry: Int) async throws {
        let stale = Array(repeating: "ID023;", count: retry + 1)
        let transport = ScriptedReplyTransport(["FA;": stale + [Self.frequency]])
        let radio = try await open(definition, transport)
        await #expect(throws: RigError.invalidResponse) { try await radio.getFrequency(vfo: .a) }
        // The first read plus `retry` rereads; the right reply is never reached.
        #expect(await transport.pendingReplyCount == 1)
        #expect(await transport.writes == ["FA;"])
    }

    /// `?;`, `N;`, `E;`, `O;` are handled before the prefix check
    /// (kenwood.c:566-670), so they are not read past.
    @Test func kenwoodErrorReplyIsNotReadPast() async throws {
        let transport = ScriptedReplyTransport(["FA;": ["?;", Self.frequency]])
        let radio = try await open(.Kenwood.ts590SG, transport)
        await #expect(throws: RigError.self) { try await radio.getFrequency(vfo: .a) }
        #expect(await transport.pendingReplyCount == 1)
    }

    /// `PS` is exempt from the check (kenwood.c:680).
    @Test func psIsExemptFromThePrefixCheck() {
        #expect(KenwoodReplyPrefix.expected(for: "PS") == nil)
        #expect(KenwoodReplyPrefix.expected(for: "PS1") == "PS")
        #expect(KenwoodReplyPrefix.expected(for: "SM0") == "SM")
    }

    // MARK: - Elecraft

    @Test(arguments: [RadioDefinition.Elecraft.k2, .Elecraft.k3, .Elecraft.kx3])
    func elecraftQueryReadsPastAStaleReplyAfterAFlush(definition: RadioDefinition) async throws {
        let transport = ScriptedReplyTransport(["FA;": ["ID017;", Self.frequency]])
        let radio = try await open(definition, transport)
        #expect(try await radio.getFrequency(vfo: .a) == 14_074_000)
        #expect(await transport.operations == ["flush", "FA;"])
    }

    /// `.retry`: K2 10 (k2.c:140), K3 and KX3 5 (k3.c:247, 747).
    @Test(arguments: [(RadioDefinition.Elecraft.k2, 10), (.Elecraft.k3, 5), (.Elecraft.kx3, 5)])
    func elecraftQueryFailsAfterTheBackendRetryCount(definition: RadioDefinition, retry: Int) async throws {
        let stale = Array(repeating: "ID017;", count: retry + 1)
        let transport = ScriptedReplyTransport(["FA;": stale + [Self.frequency]])
        let radio = try await open(definition, transport)
        await #expect(throws: RigError.invalidResponse) { try await radio.getFrequency(vfo: .a) }
        #expect(await transport.pendingReplyCount == 1)
    }

    /// The K4 keeps its `k4_query`-style boundary path: no per-operation flush
    /// and no reread (kenwood.c:1175-1215).
    @Test func k4KeepsItsBoundaryPath() async throws {
        let transport = ScriptedReplyTransport(["FA;": ["ID017;", Self.frequency]])
        let radio = try await open(.Elecraft.k4, transport)
        await #expect(throws: RigError.invalidResponse) { try await radio.getFrequency(vfo: .a) }
        #expect(await transport.operations == ["FA;"])
    }

    // MARK: - Handhelds and mobiles

    @Test(arguments: HandheldAdapter.allCases)
    func handheldQueryReadsPastAStaleLine(adapter: HandheldAdapter) async throws {
        let transport = ScriptedReplyTransport([adapter.frequencyQuery: ["$GPGGA,unsolicited\r", reply(adapter)]])
        let radio = try await open(adapter, transport)
        #expect(try await radio.getFrequency(vfo: .a) == 146_000_000)
        #expect(await transport.operations == ["flush", adapter.frequencyQuery])
    }

    /// `.retry` 3 on every handheld backend (thd72.c, thd74.c:2744,
    /// tmd710.c:276, thf6a.c:136).
    @Test(arguments: HandheldAdapter.allCases)
    func handheldQueryFailsAfterThreeRereads(adapter: HandheldAdapter) async throws {
        let stale = Array(repeating: "$GPGGA,unsolicited\r", count: 4)
        let transport = ScriptedReplyTransport([adapter.frequencyQuery: stale + [reply(adapter)]])
        let radio = try await open(adapter, transport)
        await #expect(throws: RigError.invalidResponse) { try await radio.getFrequency(vfo: .a) }
        #expect(await transport.pendingReplyCount == 1)
    }

    // MARK: - Hamgeek uSDX and (tr)uSDX

    @Test(arguments: [RadioDefinition.Hamgeek.usdx, .DL2MAN.truSDX])
    func usdxQueryReadsPastAStaleReplyAfterAFlush(definition: RadioDefinition) async throws {
        let transport = ScriptedReplyTransport(["FA;": ["ID020;", Self.frequency]])
        let radio = try await open(definition, transport)
        #expect(try await radio.getFrequency(vfo: .a) == 14_074_000)
        #expect(await transport.operations == ["flush", "FA;"])
    }

    /// `.retry` 3 (hamgeek.c, trusdx.c).
    @Test(arguments: [RadioDefinition.Hamgeek.usdx, .DL2MAN.truSDX])
    func usdxQueryFailsAfterThreeRereads(definition: RadioDefinition) async throws {
        let stale = Array(repeating: "ID020;", count: 4)
        let transport = ScriptedReplyTransport(["FA;": stale + [Self.frequency]])
        let radio = try await open(definition, transport)
        await #expect(throws: RigError.invalidResponse) { try await radio.getFrequency(vfo: .a) }
        #expect(await transport.pendingReplyCount == 1)
    }

    // MARK: - QMX

    /// `qrplabs_qmx_open` sends `AI0` with `ID` verification after
    /// `kenwood_open`'s `ID` (qmx.c:470-481).
    @Test func qmxConnectVerifiesAI0WithID() async throws {
        let transport = ScriptedReplyTransport(["ID;": ["ID020;"], Self.qmxProbe: ["?;"]])
        let radio = QRPLabsQMXProtocol(transport: transport)
        try await radio.connect()
        #expect(await transport.writes == ["ID;", "AI0;", "ID;", Self.qmxProbe])
        #expect(await transport.isOpen)
    }

    /// qmx.c:481 fails the open when `AI0` is not accepted.
    @Test func qmxConnectFailsWhenAI0IsRejected() async throws {
        let transport = ScriptedReplyTransport(["ID;": ["ID020;"], "AI0;": ["?;"]])
        let radio = QRPLabsQMXProtocol(transport: transport)
        await #expect(throws: RigError.self) { try await radio.connect() }
        #expect(await transport.writes == ["ID;", "AI0;", "ID;"])
        #expect(await !transport.isOpen)
    }

    @Test func qmxAdapterQueryReadsPastAStaleReply() async throws {
        let transport = ScriptedReplyTransport(["MD;": ["ID020;", "MD2;"]])
        let radio = QRPLabsQMXProtocol(transport: transport)
        try await transport.open()
        #expect(try await radio.getMode(vfo: .a) == .usb)
        #expect(await transport.operations == ["flush", "MD;"])
    }

    // MARK: - Helpers

    private static let qmxProbe = "MMDisplay/controls|Pwr/SWR display|Power fullscale;"

    private func open(_ definition: RadioDefinition, _ transport: ScriptedReplyTransport) async throws
        -> any CATProtocol {
        let radio = definition.createProtocol(transport: transport)
        try await transport.open()
        return radio
    }

    private func open(_ adapter: HandheldAdapter, _ transport: ScriptedReplyTransport) async throws
        -> any CATProtocol {
        try await transport.open()
        switch adapter {
        case .thd72, .thd74:
            return THD72Protocol(transport: transport, capabilities: .full,
                                 family: adapter == .thd72 ? .thd72 : .thd74)
        case .tm: return TMFamilyCAT(transport: transport, capabilities: .full)
        case .thf: return THFamilyCAT(transport: transport, capabilities: .full)
        }
    }

    private func reply(_ adapter: HandheldAdapter) -> String {
        adapter == .thf ? "FQ 00146000000,0\r" : adapter.initialRecord(band: 0) + "\r"
    }
}

/// Queues each command's scripted frames when it is written; `flush()` drops
/// whatever is queued. Records flushes and writes in order.
private actor ScriptedReplyTransport: SerialTransport {
    var isOpen = false
    var operations: [String] = []
    var writes: [String] { operations.filter { $0 != "flush" } }
    var pendingReplyCount: Int { pending.count }
    private let script: [String: [String]]
    private var pending: [String] = []

    init(_ script: [String: [String]]) { self.script = script }

    func open() async throws { isOpen = true }
    func close() async { isOpen = false }
    func flush() async throws { pending.removeAll(); operations.append("flush") }
    func setDTR(_ enabled: Bool) async throws {}
    func setRTS(_ enabled: Bool) async throws {}
    func write(_ data: Data) async throws {
        guard isOpen else { throw RigError.notConnected }
        let command = String(decoding: data, as: UTF8.self)
        operations.append(command)
        if command == "ID;", script[command] == nil { pending.append("ID020;") } // set verification
        pending += script[command] ?? []
    }
    func read(timeout: TimeInterval) async throws -> Data {
        try await readUntil(terminator: 0x3B, timeout: timeout)
    }
    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        guard isOpen else { throw RigError.notConnected }
        guard !pending.isEmpty else { throw RigError.timeout }
        return Data(pending.removeFirst().utf8)
    }
}
