import Foundation
import Testing
@testable import RigControl

@Suite struct YaesuTransactionTests {
    @Test(arguments: ["MD02;", "MD1C;"])
    func splitModeRestoresReceiverBeforeQueuedRead(modeReply: String) async throws {
        let transport = PausedYaesuTransport(reply: "VS0;", modeReply: modeReply)
        let radio = YaesuCATProtocol(
            transport: transport, capabilities: .full,
            quirks: .newcatNoST.withReceiveVFOSelection()
        )
        try await radio.connect()
        await transport.resetWrites()
        let split = Task { try await radio.getSplitMode() }
        try #require(await transport.waitForPausedRead())
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(radio)
        let writesWhilePaused = await transport.writes
        await transport.resumeRead()

        if modeReply == "MD02;" {
            #expect(try await split.value == .usb)
        } else {
            await #expect(throws: RigError.self) { _ = try await split.value }
        }
        #expect(try await frequency.value == 14_074_000)
        #expect(queued)
        #expect(writesWhilePaused == ["VS;"])
        #expect(await transport.writes == [
            "VS;", "VS1;", "ID;", "MD0;", "VS0;", "ID;", "FA;"
        ])
    }

    @Test func frequencyWaitsForCompleteSplitRoutingRead() async throws {
        let (radio, transport) = try await makeRadio()
        let split = Task { try await radio.getSplitRouting() }
        try #require(await transport.waitForPausedRead())
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(radio)
        let writesWhilePaused = await transport.writes
        await transport.resumeRead()

        let routing = try await split.value
        #expect(try await frequency.value == 14_074_000)
        #expect(queued)
        #expect(writesWhilePaused == ["ST;"])
        #expect(!routing.enabled)
        #expect(await transport.writes == ["ST;", "FT;", "FA;"])
    }

    @Test func cancelledQueuedCallDoesNotWriteAndReleasesGate() async throws {
        let (radio, transport) = try await makeRadio()
        let split = Task { try await radio.getSplitRouting() }
        try #require(await transport.waitForPausedRead())
        let cancelled = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(radio)
        cancelled.cancel()
        await transport.resumeRead()
        _ = try await split.value
        await #expect(throws: CancellationError.self) { _ = try await cancelled.value }

        #expect(queued)
        #expect(await transport.writes == ["ST;", "FT;"])
        #expect(try await radio.getFrequency(vfo: .a) == 14_074_000)
    }

    @Test func malformedSplitReplyReleasesGateForNextCall() async throws {
        let (radio, transport) = try await makeRadio(reply: "ST9;")
        let split = Task { try await radio.getSplitRouting() }
        try #require(await transport.waitForPausedRead())
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(radio)
        await transport.resumeRead()
        await #expect(throws: RigError.self) { _ = try await split.value }

        #expect(queued)
        #expect(try await frequency.value == 14_074_000)
        #expect(await transport.writes == ["ST;", "FA;"])
    }

    @Test func disconnectWaitsForPendingReply() async throws {
        let (radio, transport) = try await makeRadio()
        let split = Task { try await radio.getSplitRouting() }
        try #require(await transport.waitForPausedRead())
        let disconnect = Task { await radio.disconnect() }
        let queued = await waitForQueue(radio)
        let openWhilePaused = await transport.isOpen
        await transport.resumeRead()
        _ = try await split.value
        await disconnect.value

        #expect(queued && openWhilePaused)
        #expect(await !transport.isOpen)
    }

    @Test(arguments: ["ST0;", "ST1;"], ["FT1;", "FT9;"])
    func transmitRoutingReplyRetainsOwnership(splitReply: String, txReply: String) async throws {
        let transport = PausedYaesuTransport(reply: splitReply, pauseCommand: "FT;", txReply: txReply)
        let radio = try #require(RadioDefinition.Yaesu.ft710.createProtocol(transport: transport) as? YaesuCATProtocol)
        try await radio.connect()
        await transport.resetWrites()
        let split = Task { try await radio.getSplitRouting() }
        try #require(await transport.waitForPausedRead())
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(radio)
        #expect(await transport.writes == ["ST;", "FT;"])
        await transport.resumeRead()
        if txReply == "FT1;" {
            let routing = try await split.value
            #expect(routing.enabled == (splitReply == "ST1;") && routing.txVFO == .b)
        } else {
            await #expect(throws: RigError.self) { _ = try await split.value }
        }
        #expect(queued)
        #expect(try await frequency.value == 14_074_000)
        #expect(await transport.writes == ["ST;", "FT;", "FA;"])
    }

    @Test(arguments: ["AN010;", "AN011;"])
    func antennaReadRetainsOwnershipAndReleasesAfterFailure(reply: String) async throws {
        let transport = PausedYaesuTransport(reply: reply, pauseCommand: "AN0;")
        let radio = try #require(RadioDefinition.Yaesu.ft950.createProtocol(transport: transport) as? YaesuCATProtocol)
        try await radio.connect()
        await transport.resetWrites()
        let antenna = Task { try await radio.getAntenna() }
        try #require(await transport.waitForPausedRead())
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(radio)
        #expect(await transport.writes == ["AN0;"])
        await transport.resumeRead()
        if reply == "AN010;" {
            #expect(try await antenna.value == 1)
        } else {
            await #expect(throws: RigError.self) { _ = try await antenna.value }
        }
        #expect(queued)
        #expect(try await frequency.value == 14_074_000)
        #expect(await transport.writes == ["AN0;", "FA;"])
    }

    @Test(arguments: ["EX0321;", "EX0323;", "timeout"])
    func antennaMenuRetainsOwnershipThroughReplyOrFailure(menuReply: String) async throws {
        let transport = PausedYaesuTransport(reply: "AN030;", modeReply: menuReply, pauseCommand: "EX032;")
        let radio = try #require(RadioDefinition.Yaesu.ftdx3000.createProtocol(transport: transport) as? YaesuCATProtocol)
        try await radio.connect()
        await transport.resetWrites()
        let route = Task { try await radio.ftdx3000AntennaRouting() }
        try #require(await transport.waitForPausedRead())
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(radio)
        #expect(await transport.writes == ["AN0;", "EX032;"])
        await transport.resumeRead()
        if menuReply == "EX0321;" {
            let result = try await route.value
            #expect(result.current == 1 && result.tx == 1 && result.rx == 3)
        } else {
            await #expect(throws: RigError.self) { _ = try await route.value }
        }
        #expect(queued)
        #expect(try await frequency.value == 14_074_000)
        #expect(await transport.writes == ["AN0;", "EX032;", "FA;"])
    }

    @Test(arguments: ["AN011;", "AN021;", "AN012;"])
    func ft2000RoutingReadRetainsOwnership(reply: String) async throws {
        let transport = PausedYaesuTransport(reply: reply, pauseCommand: "AN0;")
        let radio = try #require(RadioDefinition.Yaesu.ft2000.createProtocol(transport: transport) as? YaesuCATProtocol)
        try await radio.connect()
        await transport.resetWrites()
        let route = Task { try await radio.ft2000AntennaRouting() }
        try #require(await transport.waitForPausedRead())
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(radio)
        #expect(await transport.writes == ["AN0;"])
        await transport.resumeRead()
        if reply == "AN012;" {
            await #expect(throws: RigError.self) { _ = try await route.value }
        } else {
            let result = try await route.value
            #expect(result.current == (reply == "AN011;" ? 1 : 2))
            #expect(result.tx == result.current && result.rx == 5)
        }
        #expect(queued)
        #expect(try await frequency.value == 14_074_000)
        #expect(await transport.writes == ["AN0;", "FA;"])
    }

    @Test(arguments: ["VS1;", "VS9;"])
    func currentAntennaSetterOwnsReceiverQueryAndVerification(reply: String) async throws {
        let transport = PausedYaesuTransport(reply: reply, pauseCommand: "VS;")
        let radio = try #require(RadioDefinition.Yaesu.ftdx5000.createProtocol(transport: transport) as? YaesuCATProtocol)
        try await radio.connect()
        await transport.resetWrites()
        let antenna = Task { try await radio.selectCurrentAntenna(2) }
        try #require(await transport.waitForPausedRead())
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(radio)
        #expect(await transport.writes == ["VS;"])
        await transport.resumeRead()
        if reply == "VS1;" {
            try await antenna.value
            #expect(await transport.writes.prefix(3) == ["VS;", "AN12;", "ID;"])
        } else {
            await #expect(throws: RigError.self) { try await antenna.value }
        }
        #expect(queued)
        #expect(try await frequency.value == 14_074_000)
        #expect(await transport.writes.last == "FA;")
    }

    private func makeRadio(reply: String = "ST0;") async throws
        -> (YaesuCATProtocol, PausedYaesuTransport) {
        let transport = PausedYaesuTransport(reply: reply, pauseCommand: "ST;")
        let radio = try #require(
            RadioDefinition.Yaesu.ft710.createProtocol(transport: transport) as? YaesuCATProtocol
        )
        try await radio.connect()
        await transport.resetWrites()
        return (radio, transport)
    }

    private func waitForQueue(_ radio: YaesuCATProtocol) async -> Bool {
        // Sleeps rather than yields, with a wide window: dozens of yield-spinning
        // waits in parallel starved CI's small runner past 2 s (2026-12-10).
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < deadline {
            if await radio.transactionGate.waitingCount > 0 { return true }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return false
    }
}

/// Holds a selected CAT reply while another public protocol call is queued.
private actor PausedYaesuTransport: SerialTransport {
    var isOpen = false
    var writes: [String] = []
    private let reply: String
    private let modeReply: String
    private let pauseCommand: String
    private let txReply: String
    private var paused: CheckedContinuation<Void, Never>?
    private var didPause = false

    init(reply: String, modeReply: String = "MD02;", pauseCommand: String = "VS;", txReply: String = "FT0;") {
        self.reply = reply
        self.pauseCommand = pauseCommand
        self.txReply = txReply
        self.modeReply = modeReply
    }
    func open() { isOpen = true }
    func close() { isOpen = false }
    func flush() {}
    func setDTR(_ enabled: Bool) {}
    func setRTS(_ enabled: Bool) {}
    func resetWrites() { writes.removeAll() }
    func write(_ data: Data) throws {
        guard isOpen else { throw RigError.notConnected }
        writes.append(String(decoding: data, as: UTF8.self))
    }
    func read(timeout: TimeInterval) async throws -> Data {
        try await readUntil(terminator: 0x3B, timeout: timeout)
    }
    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        let command = writes.last
        if command == pauseCommand, !didPause {
            didPause = true
            await withCheckedContinuation { paused = $0 }
        }
        guard isOpen else { throw RigError.notConnected }
        switch command {
        case "EX032;":
            if modeReply == "timeout" { throw RigError.timeout }
            return Data(modeReply.utf8)
        case "AN0;": return Data(reply.utf8)
        case "VS;": return Data(reply.utf8)
        case "ST;": return Data(reply.utf8)
        case "FT;": return Data(txReply.utf8)
        case "FA;": return Data("FA014074000;".utf8)
        case "ID;": return Data("ID0670;".utf8)
        case "MD0;": return Data(modeReply.utf8)
        default: throw RigError.invalidResponse
        }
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
    func resumeRead() {
        paused?.resume()
        paused = nil
    }
}
