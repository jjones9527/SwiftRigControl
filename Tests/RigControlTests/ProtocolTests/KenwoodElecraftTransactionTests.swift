import Foundation
import Testing
@testable import RigControl

@Suite struct KenwoodElecraftTransactionTests {
    @Test(arguments: [RadioDefinition.Kenwood.ts2000, .Kenwood.ts870S, .Kenwood.ts570D, .Kenwood.ts570S],
          [false, true])
    func shortAntennaWriteDrainsBeforeQueuedRead(definition: RadioDefinition, rejected: Bool) async throws {
        let replies = rejected ? ["ID;": [["?;", "ID019;"]]] : [:]
        let transport = PausedTextCATTransport(pauseOn: rejected ? "?;" : "ID019;", replies: replies)
        let radio = try #require(definition.createProtocol(transport: transport) as? KenwoodProtocol)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        let results = try await race(transport, gate: radio.transactionGate,
            first: { try await radio.selectAntenna(2) },
            second: { try await radio.getFrequency(vfo: .a) })
        if rejected { #expect(throws: RigError.self) { try results.0.get() } }
        else { try results.0.get() }
        #expect(try results.1.get() == 14_074_000)
        #expect(await transport.writes == ["AN2;", "ID;", "FA;"])
        #expect(await transport.pendingReplyCount == 0)
    }

    @Test(arguments: [RadioDefinition.Kenwood.ts570D, .Kenwood.ts480SAT, .Kenwood.ts480HX],
          [("FR0;", "FT1;", "FR0;"), ("FR0;", "FT1;", "FT1;"), ("FR0;", "FT9;", "FT9;")])
    func routingKeepsBothSelectorsTogether(definition: RadioDefinition, replies: (String, String, String)) async throws {
        let transport = PausedTextCATTransport(pauseOn: replies.2, replies: [
            "FR;": [[replies.0]], "FT;": [[replies.1]]
        ])
        let radio = try #require(definition.createProtocol(transport: transport) as? KenwoodProtocol)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        let results = try await race(transport, gate: radio.transactionGate,
            first: { try await radio.getSplitRouting() },
            second: { try await radio.getFrequency(vfo: .a) })
        if replies.1 == "FT9;" { #expect(throws: RigError.self) { _ = try results.0.get() } }
        else {
            let route = try results.0.get()
            #expect(route.enabled && route.txVFO == .b)
        }
        #expect(try results.1.get() == 14_074_000)
        #expect(await transport.writes == ["FR;", "FT;", "FA;"])
    }

    @Test(arguments: [false, true], [false, true])
    func ts940ToggleDrainsBeforeQueuedRead(enabled: Bool, rejected: Bool) async throws {
        let replies = rejected ? ["ID;": [["?;", "ID019;"]]] : [:]
        let transport = PausedTextCATTransport(pauseOn: rejected ? "?;" : "ID019;", replies: replies)
        let radio = try #require(RadioDefinition.Kenwood.ts940S.createProtocol(transport: transport) as? KenwoodProtocol)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        let results = try await race(transport, gate: radio.transactionGate,
            first: { try await radio.setSplit(enabled) },
            second: { try await radio.getFrequency(vfo: .a) })
        if rejected { #expect(throws: RigError.self) { try results.0.get() } }
        else { try results.0.get() }
        #expect(try results.1.get() == 14_074_000)
        #expect(await transport.writes == [enabled ? "SP1;" : "SP0;", "ID;", "FA;"])
        #expect(await transport.pendingReplyCount == 0)
    }

    @Test(arguments: [RadioDefinition.Kenwood.ts480SAT, .Kenwood.ts480HX, .Kenwood.ts570D, .Kenwood.ts570S,
                      .Kenwood.ts450S, .Kenwood.ts690S],
          [(true, -1), (true, 0), (true, 1), (false, -1), (false, 0)])
    func remainingKenwoodSplitSettersKeepTransaction(definition: RadioDefinition, request: (Bool, Int)) async throws {
        let (enabled, failureStage) = request
        var replies: [String: [[String]]] = [:]
        if failureStage == 0 { replies["ID;"] = [["?;", "ID019;"]] }
        if failureStage == 1 { replies["ID;"] = [["ID019;"], ["?;", "ID019;"]] }
        let transport = PausedTextCATTransport(pauseOn: failureStage < 0 ? "ID019;" : "?;", replies: replies)
        let radio = try #require(definition.createProtocol(transport: transport) as? KenwoodProtocol)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        let results = try await race(transport, gate: radio.transactionGate,
            first: { try await radio.setSplit(enabled) },
            second: { try await radio.getFrequency(vfo: .a) })
        if failureStage < 0 { try results.0.get() }
        else { #expect(throws: RigError.self) { try results.0.get() } }
        #expect(try results.1.get() == 14_074_000)
        let isTS570 = definition.model == "TS-570D" || definition.model == "TS-570S"
        let needsFT = failureStage != 0 && (enabled || !isTS570)
        let expected = ["FR0;", "ID;"] + (needsFT ? [enabled ? "FT1;" : "FT0;", "ID;"] : []) + ["FA;"]
        #expect(await transport.writes == expected)
        #expect(await transport.pendingReplyCount == 0)
    }

    @Test(arguments: ["TB0;", "TB1;", "TB9;"])
    func ts890RoutingRetainsOwnershipThroughTB(status: String) async throws {
        let transport = PausedTextCATTransport(pauseOn: status, replies: [
            "FT;": [["FT1;"]], "TB;": [[status]]
        ])
        let radio = try #require(RadioDefinition.Kenwood.ts890S.createProtocol(transport: transport) as? KenwoodProtocol)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        let results = try await race(transport, gate: radio.transactionGate,
            first: { try await radio.getSplitRouting() },
            second: { try await radio.getFrequency(vfo: .a) })
        if status == "TB9;" {
            #expect(throws: RigError.self) { _ = try results.0.get() }
        } else {
            let routing = try results.0.get()
            #expect(routing.enabled == (status == "TB1;") && routing.txVFO == .b)
        }
        #expect(try results.1.get() == 14_074_000)
        #expect(await transport.writes == ["FT;", "TB;", "FA;"])
        #expect(await transport.pendingReplyCount == 0)
    }

    @Test(arguments: [false, true], [-1, 0, 1])
    func kenwoodSplitSelectionAndTransmitStayTogether(enabled: Bool, failureStage: Int) async throws {
        var replies: [String: [[String]]] = [:]
        if failureStage == 0 { replies["ID;"] = [["?;", "ID019;"]] }
        if failureStage == 1 { replies["ID;"] = [["ID019;"], ["?;", "ID019;"]] }
        let transport = PausedTextCATTransport(pauseOn: failureStage < 0 ? "ID019;" : "?;", replies: replies)
        let radio = try #require(RadioDefinition.Kenwood.ts590SG.createProtocol(transport: transport) as? KenwoodProtocol)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        let results = try await race(transport, gate: radio.transactionGate,
            first: { try await radio.setSplit(enabled) },
            second: { try await radio.getFrequency(vfo: .a) })
        if failureStage < 0 { try results.0.get() }
        else { #expect(throws: RigError.self) { try results.0.get() } }
        #expect(try results.1.get() == 14_074_000)
        let commands = failureStage == 0 ? ["FR0;", "ID;", "FA;"]
            : ["FR0;", "ID;", enabled ? "FT1;" : "FT0;", "ID;", "FA;"]
        #expect(await transport.writes == commands)
        #expect(await transport.pendingReplyCount == 0)
    }

    @Test(arguments: [-1, 0, 1])
    func ts990SplitSelectionAndEnableStayTogether(failureStage: Int) async throws {
        var replies: [String: [[String]]] = ["ID;": [["ID022;"]]]
        if failureStage == 0 { replies["ID;"] = [["?;", "ID022;"]] }
        if failureStage == 1 { replies["ID;"] = [["ID022;"], ["?;", "ID022;"]] }
        let transport = PausedTextCATTransport(pauseOn: failureStage < 0 ? "ID022;" : "?;", replies: replies)
        let radio = try #require(RadioDefinition.Kenwood.ts990S.createProtocol(transport: transport) as? KenwoodProtocol)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        let results = try await race(transport, gate: radio.transactionGate,
            first: { try await radio.setSplit(true) },
            second: { try await radio.getFrequency(vfo: .a) })
        if failureStage < 0 { try results.0.get() }
        else { #expect(throws: RigError.self) { try results.0.get() } }
        #expect(try results.1.get() == 14_074_000)
        let commands = failureStage == 0 ? ["CB0;", "ID;", "FA;"] : ["CB0;", "ID;", "TB1;", "ID;", "FA;"]
        #expect(await transport.writes == commands)
        #expect(await transport.pendingReplyCount == 0)
    }

    @Test(arguments: ["MD2;", "MDx;"])
    func kenwoodRestoresReceiverBeforeQueuedRead(modeReply: String) async throws {
        var status = Array(repeating: Character("0"), count: 37)
        status[0] = "I"
        status[1] = "F"
        let transport = PausedTextCATTransport(pauseOn: String(status) + ";", replies: [
            "IF;": [[String(status) + ";"]], "MD;": [[modeReply]]
        ])
        let radio = try #require(RadioDefinition.Kenwood.ts590SG.createProtocol(transport: transport) as? KenwoodProtocol)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        let results = try await race(transport, gate: radio.transactionGate,
            first: { try await radio.getSplitMode() },
            second: { try await radio.getFrequency(vfo: .a) })
        if modeReply == "MD2;" {
            #expect(try results.0.get() == .usb)
        } else {
            #expect(throws: RigError.self) { try results.0.get() }
        }
        #expect(try results.1.get() == 14_074_000)
        let modeCommands = modeReply == "MD2;" ? ["MD;", "DA;"] : ["MD;"]
        #expect(await transport.writes == ["IF;", "FR1;", "ID;"] + modeCommands + ["FR0;", "ID;", "FA;"])
    }

    @Test func kenwoodBandReadAndAntennaWriteAreOneTransaction() async throws {
        let transport = PausedTextCATTransport(pauseOn: "CB1;", replies: ["CB;": [["CB1;"]]])
        let radio = try #require(RadioDefinition.Kenwood.ts990S.createProtocol(transport: transport) as? KenwoodProtocol)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        let results = try await race(transport, gate: radio.transactionGate,
            first: { try await radio.selectAntenna(3) },
            second: { try await radio.getFrequency(vfo: .a) })
        try results.0.get()
        #expect(try results.1.get() == 14_074_000)
        #expect(await transport.writes == ["CB;", "AN01399;", "ID;", "FA;"])
    }

    @Test(arguments: ["RM20035;", "RM200xx;"])
    func kenwoodMeterDrainsThroughIDBeforeQueuedRead(selected: String) async throws {
        let transport = PausedTextCATTransport(pauseOn: selected, replies: [
            "RM;": [[selected, "RM30010;"]]
        ])
        let radio = try #require(RadioDefinition.Kenwood.ts890S.createProtocol(transport: transport) as? KenwoodProtocol)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        let results = try await race(transport, gate: radio.transactionGate,
            first: { try await radio.getSWR() },
            second: { try await radio.getFrequency(vfo: .a) })
        if selected == "RM20035;" {
            #expect(try results.0.get().raw == 35)
        } else {
            #expect(throws: RigError.self) { try results.0.get() }
        }
        #expect(try results.1.get() == 14_074_000)
        #expect(await transport.writes == ["RM21;", "ID;", "RM;", "ID;", "FA;"])
        #expect(await transport.pendingReplyCount == 0)
    }

    @Test func elecraftDataModeWritesStayTogether() async throws {
        let (radio, transport) = try await makeElecraft(pauseOn: "ID019;")
        let results = try await race(transport, gate: radio.transactionGate,
            first: { try await radio.setMode(.dataUSB, vfo: .b) },
            second: { try await radio.getFrequency(vfo: .a) })
        try results.0.get()
        #expect(try results.1.get() == 14_074_000)
        #expect(await transport.writes == ["MD$6;", "ID;", "DT$0;", "ID;", "FA;"])
    }

    @Test func elecraftDataModeReadKeepsSubmodeReply() async throws {
        let (radio, transport) = try await makeElecraft(pauseOn: "MD$6;", replies: [
            "MD$;": [["MD$6;"]], "DT$;": [["DT$0;"]]
        ])
        let results = try await race(transport, gate: radio.transactionGate,
            first: { try await radio.getMode(vfo: .b) },
            second: { try await radio.getFrequency(vfo: .a) })
        #expect(try results.0.get() == .dataUSB)
        #expect(try results.1.get() == 14_074_000)
        #expect(await transport.writes == ["MD$;", "DT$;", "FA;"])
    }

    @Test(arguments: ["FT1;", "FT0;"])
    func k4SplitSetupFinishesVerificationBeforeQueuedRead(splitReply: String) async throws {
        // FT0 then the scripted reply: FT1 confirms; FT0 means the K4 kept
        // split off, which verified writes report as a refusal (8963b31).
        let (radio, transport) = try await makeElecraft(pauseOn: "ID019;", replies: [
            "FB;": [["FB00014000000;"], ["FB00014075000;"]],
            "MD$;": [["MD$2;"], ["MD$6;"]],
            "DT$;": [["DT$0;"]], "FT;": [["FT0;"], [splitReply]]
        ])
        // Wider than the K4's 1 s so a stalled runner cannot expire the FB
        // confirmation; FT0 (retained) runs the whole window before failing.
        await radio.overrideK4ConfirmWindow(3)
        let results = try await race(transport, gate: radio.transactionGate,
            first: { try await radio.setK4SplitFrequencyMode(14_075_000, mode: .dataUSB) },
            second: { try await radio.getFrequency(vfo: .a) })
        if splitReply == "FT1;" {
            try results.0.get()
        } else {
            #expect(throws: RigError.self) { try results.0.get() }
        }
        #expect(try results.1.get() == 14_074_000)
        let prefix = [
            "FB;", "FB00014075000;", "ID;", "FB;", "FB;", "MD$;", "MD$6;", "ID;", "DT$0;", "ID;",
            "MD$;", "DT$;", "FT;", "FT1;", "ID;",
        ]
        let writes = await transport.writes
        #expect(Array(writes.prefix(prefix.count)) == prefix)
        // Confirmation polls FT only (twice when it settles), then the queued read.
        let polls = writes.dropFirst(prefix.count).dropLast()
        #expect(polls.allSatisfy { $0 == "FT;" })
        #expect(splitReply == "FT0;" || polls.count == 2)
        #expect(writes.last == "FA;")
    }

    @Test(arguments: [false, true])
    func rejectedSetDrainsVerificationBeforeQueuedRead(elecraft: Bool) async throws {
        let transport = PausedTextCATTransport(pauseOn: "?;", replies: [
            "ID;": [["?;", "ID019;"]]
        ])
        let definition: RadioDefinition = elecraft ? .Elecraft.k4 : .Kenwood.ts590SG
        let radio = definition.createProtocol(transport: transport)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        let results = try await race(transport, gate: transactionGate(radio),
            first: { try await radio.setMode(.dataUSB, vfo: .a) },
            second: { try await radio.getFrequency(vfo: .a) })
        #expect(throws: RigError.self) { try results.0.get() }
        #expect(try results.1.get() == 14_074_000)
        #expect(await transport.writes == [elecraft ? "MD6;" : "MD2;", "ID;", "FA;"])
        #expect(await transport.pendingReplyCount == 0)
    }

    @Test(arguments: [false, true])
    func elecraftPowerReadRetainsStatusAndRangeQueries(kx: Bool) async throws {
        let transport = PausedTextCATTransport(pauseOn: kx ? "TQ1;" : "TM0;", replies: [
            "TQ;": [["TQ1;"]], "TM;": [["TM0;"]],
            "BG;": [[kx ? "BG22;" : "BG10T;"]],
            "OM;": [["OM" + String(repeating: " ", count: 13) + ";"]],
            "PO;": [["PO050;"]], "PC;": [["PC1001;"]]
        ])
        let definition: RadioDefinition = kx ? .Elecraft.kx3 : .Elecraft.k3
        let radio = try #require(definition.createProtocol(transport: transport) as? ElecraftProtocol)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        let results = try await race(transport, gate: radio.transactionGate,
            first: { try await radio.getRFPowerOut() },
            second: { try await radio.getFrequency(vfo: .a) })
        #expect(try results.0.get().physicalValue == (kx ? 5 : 100))
        #expect(try results.1.get() == 14_074_000)
        #expect(await transport.writes == (kx ? ["TQ;", "BG;", "OM;", "PO;", "FA;"] : ["TM;", "BG;", "PC;", "FA;"]))
    }

    @Test(arguments: [false, true])
    func cancelledQueuedCallDoesNotWrite(elecraft: Bool) async throws {
        let transport = PausedTextCATTransport(pauseOn: "FA00014074000;")
        let definition: RadioDefinition = elecraft ? .Elecraft.k4 : .Kenwood.ts590SG
        let radio = definition.createProtocol(transport: transport)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        let gate = try await transactionGate(radio)
        let first = Task { try await radio.getFrequency(vfo: .a) }
        let paused = await transport.waitForPausedRead()
        let cancelled = Task { try await radio.getFrequency(vfo: .b) }
        let queued = await waitForQueue(gate)
        cancelled.cancel()
        await transport.resumeRead()
        #expect(paused && queued)
        #expect(try await first.value == 14_074_000)
        await #expect(throws: CancellationError.self) { _ = try await cancelled.value }
        #expect(await transport.writes == ["FA;"])
        #expect(try await radio.getFrequency(vfo: .a) == 14_074_000)
    }

    @Test(arguments: [false, true])
    func readFailureReleasesGate(elecraft: Bool) async throws {
        let transport = PausedTextCATTransport(pauseOn: "FAIL;", replies: [
            "FA;": [["FAIL;"], ["FA00014074000;"]], "ID;": [["ID017;"]],
        ])
        let definition: RadioDefinition = elecraft ? .Elecraft.k4 : .Kenwood.ts590SG
        let radio = definition.createProtocol(transport: transport)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        let results = try await race(transport, gate: transactionGate(radio),
            first: { try await radio.getFrequency(vfo: .a) },
            second: { try await radio.getFrequency(vfo: .a) })
        #expect(throws: RigError.self) { try results.0.get() }
        #expect(try results.1.get() == 14_074_000)
        // The K4 re-opens its CAT boundary after the malformed reply (98700ea).
        #expect(await transport.writes == (elecraft ? ["FA;", "ID;", "FA;"] : ["FA;", "FA;"]))
    }

    @Test(arguments: [false, true], [false, true])
    func lifecycleWaitsForPendingReply(elecraft: Bool, reconnect: Bool) async throws {
        let transport = PausedTextCATTransport(pauseOn: "FA00014074000;")
        let definition: RadioDefinition = elecraft ? .Elecraft.k4 : .Kenwood.ts590SG
        let radio = definition.createProtocol(transport: transport)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        let gate = try await transactionGate(radio)
        let first = Task { try await radio.getFrequency(vfo: .a) }
        let paused = await transport.waitForPausedRead()
        let lifecycle = Task {
            if reconnect { try await radio.connectAnsweringK2() } else { await radio.disconnect() }
        }
        let queued = await waitForQueue(gate)
        let eventsWhilePaused = await transport.lifecycle
        await transport.resumeRead()
        #expect(try await first.value == 14_074_000)
        try await lifecycle.value
        #expect(paused && queued)
        // KenwoodProtocol flushes stale input before each operation, the
        // read and a reconnect included (kenwood.c:400-401).
        let flush = elecraft ? [String]() : ["flush"]
        let connected = ["open", "flush"] + flush
        #expect(eventsWhilePaused == connected)
        #expect(await transport.lifecycle == connected + (reconnect ? flush + ["open", "flush"] : ["close"]))
    }

    private func transactionGate(_ radio: any CATProtocol) async throws -> CATTransactionGate {
        if let radio = radio as? KenwoodProtocol { return await radio.transactionGate }
        return await (try #require(radio as? ElecraftProtocol)).transactionGate
    }

    private func makeElecraft(pauseOn: String, replies: [String: [[String]]] = [:]) async throws
        -> (ElecraftProtocol, PausedTextCATTransport) {
        let transport = PausedTextCATTransport(pauseOn: pauseOn, replies: replies)
        let radio = try #require(RadioDefinition.Elecraft.k4.createProtocol(transport: transport) as? ElecraftProtocol)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        return (radio, transport)
    }

    private func race<A: Sendable, B: Sendable>(
        _ transport: PausedTextCATTransport, gate: CATTransactionGate,
        first: @escaping @Sendable () async throws -> A,
        second: @escaping @Sendable () async throws -> B
    ) async throws -> (Result<A, Error>, Result<B, Error>) {
        let firstTask = Task {
            do { return Result<A, Error>.success(try await first()) }
            catch { return Result<A, Error>.failure(error) }
        }
        let paused = await transport.waitForPausedRead()
        let writesBeforeQueue = await transport.writes
        let secondTask = Task {
            do { return Result<B, Error>.success(try await second()) }
            catch { return Result<B, Error>.failure(error) }
        }
        let queued = await waitForQueue(gate)
        let writesWhilePaused = await transport.writes
        await transport.resumeRead()
        let result = await (firstTask.value, secondTask.value)
        #expect(paused && queued)
        #expect(writesWhilePaused == writesBeforeQueue)
        return result
    }

    private func waitForQueue(_ gate: CATTransactionGate) async -> Bool {
        // Sleeps rather than yields, with a wide window: dozens of yield-spinning
        // waits in parallel starved CI's small runner past 2 s (2026-12-10).
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < deadline {
            if await gate.waitingCount > 0 { return true }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return false
    }
}

/// Queues replies at write time, including multi-frame RM and ID boundaries.
private actor PausedTextCATTransport: SerialTransport {
    var isOpen = false
    var writes: [String] = []
    var lifecycle: [String] = []
    var pendingReplyCount: Int { pendingReplies.count }
    private let pauseOn: String
    private var scriptedReplies: [String: [[String]]]
    private var pendingReplies: [String] = []
    private var paused: CheckedContinuation<Void, Never>?
    private var didPause = false
    /// Armed by `resetWrites()`, after connect, so a connect-time reply
    /// (the `ID;` that verifies `AI0;`) can't trip the pause.
    private var armed = false

    init(pauseOn: String, replies: [String: [[String]]] = [:]) {
        self.pauseOn = pauseOn
        self.scriptedReplies = replies
    }
    func open() { isOpen = true; lifecycle.append("open") }
    func close() { isOpen = false; lifecycle.append("close") }
    func flush() { pendingReplies.removeAll(); lifecycle.append("flush") }
    func setDTR(_ enabled: Bool) {}
    func setRTS(_ enabled: Bool) {}
    func resetWrites() { writes.removeAll(); armed = true }
    func write(_ data: Data) throws {
        guard isOpen else { throw RigError.notConnected }
        let command = String(decoding: data, as: UTF8.self)
        writes.append(command)
        // Scripted replies start with `resetWrites()`: connect's own `ID;`
        // (kenwood_open's probe) gets the default reply.
        if armed, var batches = scriptedReplies[command], let batch = batches.first {
            pendingReplies += batch
            if batches.count > 1 { batches.removeFirst(); scriptedReplies[command] = batches }
        } else {
            switch command {
            case "ID;": pendingReplies.append("ID019;")
            case "FA;": pendingReplies.append("FA00014074000;")
            case "DA;": pendingReplies.append("DA0;")
            case "K2;": pendingReplies.append("K20;") // K3-family connect handshake
            default: break // Set commands do not echo.
            }
        }
    }
    func read(timeout: TimeInterval) async throws -> Data {
        try await readUntil(terminator: 0x3B, timeout: timeout)
    }
    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        guard !pendingReplies.isEmpty else { throw RigError.timeout }
        let response = pendingReplies.removeFirst()
        if armed, response == pauseOn, !didPause {
            didPause = true
            await withCheckedContinuation { paused = $0 }
        }
        guard isOpen else { throw RigError.notConnected }
        if response == "FAIL;" { throw RigError.timeout }
        return Data(response.utf8)
    }
    func waitForPausedRead() async -> Bool {
        // Sleeps rather than yields, with a wide window: dozens of yield-spinning
        // waits in parallel starved CI's small runner past 2 s (2026-12-10).
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < deadline {
            if paused != nil { return true }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return false
    }
    func resumeRead() { paused?.resume(); paused = nil }
}
