import Foundation
import Testing
@testable import RigControl

@Suite struct QMXUSDXTransactionTests {
    @Test(arguments: ["PC;", "SW;"])
    func qmxMeterReplyFinishesBeforeDelegatedQuery(command: String) async throws {
        let transport = PausedQRPTransport(pauseCommand: command)
        let radio = QRPLabsQMXProtocol(transport: transport)
        try await radio.connect()
        await transport.resetWrites()
        let meter = Task { command == "PC;" ? try await radio.getRFPowerOut() : try await radio.getSWR() }
        let paused = await transport.waitForPause()
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(radio.transactionGate)
        let writesWhilePaused = await transport.writes
        await transport.resume()
        #expect(try await meter.value.physicalValue == (command == "PC;" ? 6 : 1.5))
        #expect(try await frequency.value == 14_074_000)
        #expect(paused && queued)
        #expect(writesWhilePaused == [command])
        #expect(await transport.writes == [command, "FA;"])
        #expect(await transport.pendingReplyCount == 0)
    }

    @Test func qmxDelegatedSetVerificationFinishesBeforeMeterRead() async throws {
        // Armed after connect, whose `ID;` probe and `AI0;` check read `ID` too.
        let transport = PausedQRPTransport(pauseCommand: "ID;", armed: false)
        let radio = QRPLabsQMXProtocol(transport: transport)
        try await radio.connect()
        await transport.resetWrites()
        let mode = Task { try await radio.setMode(.usb, vfo: .a) }
        let paused = await transport.waitForPause()
        let meter = Task { try await radio.getSWR() }
        let queued = await waitForQueue(radio.transactionGate)
        let writesWhilePaused = await transport.writes
        await transport.resume()
        try await mode.value
        #expect(try await meter.value.physicalValue == 1.5)
        #expect(paused && queued)
        #expect(writesWhilePaused == ["MD2;", "ID;"])
        // MD; confirms the mode (Hamlib fa018a65c, qmx.c:239-241@c615128f2).
        #expect(await transport.writes == ["MD2;", "ID;", "MD;", "SW;"])
    }

    @Test func qmxPowerScaleProbeCompletesBeforeQueuedMeterRead() async throws {
        let transport = PausedQRPTransport(pauseCommand: PausedQRPTransport.powerProbe)
        let radio = QRPLabsQMXProtocol(transport: transport)
        let connection = Task { try await radio.connect() }
        let paused = await transport.waitForPause()
        let meter = Task { try await radio.getRFPowerOut() }
        let queued = await waitForQueue(radio.transactionGate)
        let writesWhilePaused = await transport.writes
        await transport.resume()
        try await connection.value
        let reading = try await meter.value
        #expect(reading.physicalValue == 6 && reading.normalized == 0.5)
        #expect(paused && queued)
        // `ID` probe, then `AI0` verified with `ID` (qmx.c:477-481).
        let connect = ["ID;", "AI0;", "ID;", PausedQRPTransport.powerProbe]
        #expect(writesWhilePaused == connect)
        #expect(await transport.writes == connect + ["PC;"])
    }

    @Test(arguments: ["RX0;", "RX1;"])
    func usdxReleaseReplyFinishesBeforeQueuedQuery(reply: String) async throws {
        let transport = PausedQRPTransport(pauseCommand: "RX;", rxReply: reply)
        let radio = HamgeekUSDXProtocol(transport: transport)
        try await radio.connect()
        await transport.resetWrites()
        let ptt = Task { try await radio.setPTT(false) }
        let paused = await transport.waitForPause()
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(radio.transactionGate)
        let writesWhilePaused = await transport.writes
        await transport.resume()
        if reply == "RX0;" { try await ptt.value }
        else { await #expect(throws: RigError.self) { try await ptt.value } }
        #expect(try await frequency.value == 14_074_000)
        #expect(paused && queued)
        #expect(writesWhilePaused == ["RX;"])
        #expect(await transport.writes == ["RX;", "FA;"])
    }

    @Test(arguments: [false, true])
    func failedReadReleasesGate(usdx: Bool) async throws {
        let (radio, transport, gate) = try await makeRadio(usdx: usdx, failRead: true)
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let paused = await transport.waitForPause()
        let second = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(gate)
        await transport.resume()
        await #expect(throws: RigError.self) { _ = try await frequency.value }
        #expect(try await second.value == 14_074_000)
        #expect(paused && queued)
        #expect(await transport.writes == ["FA;", "FA;"])
    }

    @Test(arguments: [false, true])
    func cancelledQueuedCallDoesNotWrite(usdx: Bool) async throws {
        let (radio, transport, gate) = try await makeRadio(usdx: usdx)
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let paused = await transport.waitForPause()
        let cancelled = Task { try await radio.getMode(vfo: .a) }
        let queued = await waitForQueue(gate)
        cancelled.cancel()
        await transport.resume()
        _ = try await frequency.value
        await #expect(throws: CancellationError.self) { _ = try await cancelled.value }
        #expect(paused && queued)
        #expect(await transport.writes == ["FA;"])
        #expect(try await radio.getMode(vfo: .a) == .usb)
    }

    @Test(arguments: [false, true], [false, true])
    func lifecycleWaitsForPendingReply(usdx: Bool, reconnect: Bool) async throws {
        let (radio, transport, gate) = try await makeRadio(usdx: usdx)
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let paused = await transport.waitForPause()
        let lifecycle = Task {
            if reconnect { try await radio.connect() } else { await radio.disconnect() }
        }
        let queued = await waitForQueue(gate)
        let eventsWhilePaused = await transport.lifecycle
        await transport.resume()
        #expect(try await frequency.value == 14_074_000)
        try await lifecycle.value
        #expect(paused && queued)
        // Both flush stale input before each operation, the read and a
        // reconnect included (kenwood.c:400-401); the QMX connect's power-scale
        // probe flushes too, as qmx.c's kenwood_transaction does.
        let connect = usdx ? ["open", "flush"] : ["open", "flush", "flush"]
        let connected = connect + ["flush"]
        #expect(eventsWhilePaused == connected)
        #expect(await transport.lifecycle == connected + (reconnect ? ["flush"] + connect : ["close"]))
    }

    private func makeRadio(usdx: Bool, failRead: Bool = false) async throws
        -> (any CATProtocol, PausedQRPTransport, CATTransactionGate) {
        let transport = PausedQRPTransport(pauseCommand: "FA;", failRead: failRead)
        let radio: any CATProtocol
        let gate: CATTransactionGate
        if usdx {
            let instance = HamgeekUSDXProtocol(transport: transport)
            radio = instance
            gate = await instance.transactionGate
        } else {
            let instance = QRPLabsQMXProtocol(transport: transport)
            radio = instance
            gate = await instance.transactionGate
        }
        try await radio.connect()
        await transport.resetWrites()
        return (radio, transport, gate)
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

private actor PausedQRPTransport: SerialTransport {
    static let powerProbe = "MMDisplay/controls|Pwr/SWR display|Power fullscale;"
    var isOpen = false
    var writes: [String] = []
    var lifecycle: [String] = []
    var pendingReplyCount: Int { replies.count }
    private var replies: [(command: String, reply: String)] = []
    private let pauseCommand: String
    private let rxReply: String
    private let failRead: Bool
    private var didPause = false
    private var paused: CheckedContinuation<Void, Never>?

    private var armed: Bool

    init(pauseCommand: String, rxReply: String = "RX0;", failRead: Bool = false, armed: Bool = true) {
        self.armed = armed
        self.pauseCommand = pauseCommand
        self.rxReply = rxReply
        self.failRead = failRead
    }
    func open() { isOpen = true; lifecycle.append("open") }
    func close() { isOpen = false; lifecycle.append("close") }
    func flush() { replies.removeAll(); lifecycle.append("flush") }
    func setDTR(_ enabled: Bool) {}
    func setRTS(_ enabled: Bool) {}
    func resetWrites() { writes.removeAll(); armed = true }
    func write(_ data: Data) throws {
        guard isOpen else { throw RigError.notConnected }
        let command = String(decoding: data, as: UTF8.self)
        writes.append(command)
        let response: String
        switch command {
        case Self.powerProbe: response = "MM12W;"
        case "PC;": response = "PC060;"
        case "SW;": response = "SW150;"
        case "ID;": response = "ID019;"
        case "FA;": response = "FA00014074000;"
        case "MD;": response = "MD2;"
        case "RX;": response = rxReply
        default: return
        }
        replies.append((command, response))
    }
    func read(timeout: TimeInterval) async throws -> Data {
        try await readUntil(terminator: 0x3B, timeout: timeout)
    }
    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        guard !replies.isEmpty else { throw RigError.timeout }
        let response = replies.removeFirst()
        if armed, response.command == pauseCommand, !didPause {
            didPause = true
            await withCheckedContinuation { paused = $0 }
            if failRead { throw RigError.timeout }
        }
        guard isOpen else { throw RigError.notConnected }
        return Data(response.reply.utf8)
    }
    func waitForPause() async -> Bool {
        // Sleeps rather than yields, with a wide window: dozens of yield-spinning
        // waits in parallel starved CI's small runner past 2 s (2026-12-10).
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < deadline {
            if paused != nil { return true }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return false
    }
    func resume() { paused?.resume(); paused = nil }
}
