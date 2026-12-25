import Foundation
import Testing
@testable import RigControl

@Suite struct TenTecTransactionTests {
    @Test func legacyFrequencyUsesModeAfterItsWriteCommits() async throws {
        let transport = PausedTenTecTransport(pauseWrite: true)
        let radio = TenTecLegacyProtocol(transport: transport, capabilities: .full)
        try await radio.connect()
        let mode = Task { try await radio.setMode(.lsb, vfo: .a) }
        let paused = await transport.waitForPause()
        let frequency = Task { try await radio.setFrequency(7_100_000, vfo: .a) }
        let queued = await waitForQueue(radio.transactionGate)
        let writesWhilePaused = await transport.writes
        await transport.resume()
        try await mode.value
        try await frequency.value
        #expect(paused && queued)
        #expect(writesWhilePaused == [Array("M2\r".utf8)])
        // LSB 7.1 MHz: CTF=20838, FTF=12831, BTF=25662, as pinned by
        // TenTecTuningFactorTests against the Hamlib formula.
        #expect(await transport.writes == [Array("M2\r".utf8), [0x4E, 0x51, 0x66, 0x32, 0x1F, 0x64, 0x3E, 0x0D]])
        #expect(try await radio.getMode(vfo: .a) == .lsb)
        #expect(try await radio.getFrequency(vfo: .a) == 7_100_000)
    }

    @Test func legacyCachedReadWaitsForFrequencyWrite() async throws {
        let transport = PausedTenTecTransport(pauseWrite: true)
        let radio = TenTecLegacyProtocol(transport: transport, capabilities: .full)
        try await radio.connect()
        let set = Task { try await radio.setFrequency(14_200_000, vfo: .a) }
        let paused = await transport.waitForPause()
        let get = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(radio.transactionGate)
        await transport.resume()
        try await set.value
        #expect(try await get.value == 14_200_000)
        #expect(paused && queued)
        #expect(await transport.writes.count == 1)
    }

    @Test func orionQueryReplyIsConsumedBeforeSet() async throws {
        let transport = PausedTenTecTransport()
        let radio = TenTecOrionProtocol(transport: transport, radioModel: .orion, capabilities: .full)
        try await radio.connect()
        let mode = Task { try await radio.getMode(vfo: .a) }
        let paused = await transport.waitForPause()
        let ptt = Task { try await radio.setPTT(false) }
        let queued = await waitForQueue(radio.transactionGate)
        let writesWhilePaused = await transport.writes
        await transport.resume()
        #expect(try await mode.value == .usb)
        try await ptt.value
        #expect(paused && queued)
        #expect(writesWhilePaused == [Array("?RMM\r".utf8)])
        #expect(await transport.writes == [Array("?RMM\r".utf8), Array("*TU\r".utf8)])
    }

    @Test(arguments: [false, true], [false, true])
    func failedReadReleasesOwnership(legacy: Bool, malformed: Bool) async throws {
        let (radio, transport, gate) = try await makeRadio(legacy: legacy,
            failure: malformed ? "malformed" : "timeout")
        let first = Task { try await reading(radio, legacy: legacy) }
        let paused = await transport.waitForPause()
        let second = Task { try await reading(radio, legacy: legacy) }
        let queued = await waitForQueue(gate)
        await transport.resume()
        await #expect(throws: RigError.self) { _ = try await first.value }
        try await second.value
        #expect(paused && queued)
        #expect(await transport.writes.count == 2)
    }

    @Test(arguments: [false, true])
    func cancelledQueuedCallDoesNotWrite(legacy: Bool) async throws {
        let (radio, transport, gate) = try await makeRadio(legacy: legacy)
        let first = Task { try await reading(radio, legacy: legacy) }
        let paused = await transport.waitForPause()
        let cancelled = Task { try await reading(radio, legacy: legacy) }
        let queued = await waitForQueue(gate)
        cancelled.cancel()
        await transport.resume()
        try await first.value
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        #expect(paused && queued)
        #expect(await transport.writes.count == 1)
        try await reading(radio, legacy: legacy)
    }

    @Test(arguments: [false, true], [false, true])
    func lifecycleWaitsForPendingReply(legacy: Bool, reconnect: Bool) async throws {
        let (radio, transport, gate) = try await makeRadio(legacy: legacy)
        let first = Task { try await reading(radio, legacy: legacy) }
        let paused = await transport.waitForPause()
        let lifecycle = Task {
            if reconnect { try await radio.connect() } else { await radio.disconnect() }
        }
        let queued = await waitForQueue(gate)
        let eventsWhilePaused = await transport.lifecycle
        await transport.resume()
        try await first.value
        try await lifecycle.value
        #expect(paused && queued)
        // The legacy signal read (`X`) flushes first, as Hamlib's tentec_transaction (tentec.c:65).
        let opened = legacy ? ["open", "flush", "flush"] : ["open", "flush"]
        #expect(eventsWhilePaused == opened)
        #expect(await transport.lifecycle == opened + (reconnect ? ["open", "flush"] : ["close"]))
    }

    /// Hamlib's tt538_transaction goes through tentec_transaction, which flushes
    /// before every write (tentec.c:65, jupiter.c:253 at ba5c3640c): set commands
    /// with no reply too. The RX-320 / Pegasus setters write without a flush.
    @Test func jupiterFlushesBeforeEveryWriteAndLegacySettersDoNot() async throws {
        let jupiterTransport = PausedTenTecTransport(pauseWrite: false, failure: nil)
        let jupiter = TenTecLegacyProtocol(transport: jupiterTransport, capabilities: .full, isJupiter: true)
        try await jupiter.connect()
        try await jupiter.setPTT(true)
        try await jupiter.setSplit(false)
        #expect(await jupiterTransport.lifecycle == ["open", "flush", "flush", "flush"])
        #expect(await jupiterTransport.writes == [Array("Q1\r".utf8), Array("*O0\r".utf8)])

        let legacyTransport = PausedTenTecTransport(pauseWrite: false, failure: nil)
        let legacy = TenTecLegacyProtocol(transport: legacyTransport, capabilities: .full)
        try await legacy.connect()
        try await legacy.setMode(.lsb, vfo: .a)
        #expect(await legacyTransport.lifecycle == ["open", "flush"])
    }

    private func reading(_ radio: any CATProtocol, legacy: Bool) async throws {
        if legacy {
            let legacyRadio = try #require(radio as? TenTecLegacyProtocol)
            #expect(try await legacyRadio.getSignalStrength().raw == 84)
        } else {
            #expect(try await radio.getMode(vfo: .a) == .usb)
        }
    }

    private func makeRadio(legacy: Bool, failure: String? = nil) async throws
        -> (any CATProtocol, PausedTenTecTransport, CATTransactionGate) {
        let transport = PausedTenTecTransport(failure: failure)
        let radio: any CATProtocol
        let gate: CATTransactionGate
        if legacy {
            let instance = TenTecLegacyProtocol(transport: transport, capabilities: .full)
            radio = instance
            gate = await instance.transactionGate
        } else {
            let instance = TenTecOrionProtocol(transport: transport, radioModel: .orion, capabilities: .full)
            radio = instance
            gate = await instance.transactionGate
        }
        try await radio.connect()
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

private actor PausedTenTecTransport: SerialTransport {
    var isOpen = false
    var writes: [[UInt8]] = []
    var lifecycle: [String] = []
    private var replies: [Data] = []
    private let pauseWrite: Bool
    private let failure: String?
    private var didPause = false
    private var paused: CheckedContinuation<Void, Never>?

    init(pauseWrite: Bool = false, failure: String? = nil) {
        self.pauseWrite = pauseWrite
        self.failure = failure
    }
    func open() { isOpen = true; lifecycle.append("open") }
    func close() { isOpen = false; lifecycle.append("close") }
    func flush() { replies.removeAll(); lifecycle.append("flush") }
    func setDTR(_ enabled: Bool) {}
    func setRTS(_ enabled: Bool) {}
    func write(_ data: Data) async throws {
        guard isOpen else { throw RigError.notConnected }
        writes.append(Array(data))
        if pauseWrite, !didPause {
            didPause = true
            await withCheckedContinuation { paused = $0 }
        }
        if data == Data("?RMM\r".utf8) { replies.append(Data("@RMMU\r".utf8)) }
        else if data == Data("X\r".utf8) { replies.append(Data([84, 0x0D])) }
    }
    func read(timeout: TimeInterval) async throws -> Data {
        try await readUntil(terminator: 0x0D, timeout: timeout)
    }
    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        guard !replies.isEmpty else { throw RigError.timeout }
        let reply = replies.removeFirst()
        if !pauseWrite, !didPause {
            didPause = true
            await withCheckedContinuation { paused = $0 }
            if failure == "timeout" { throw RigError.timeout }
            if failure == "malformed" { return Data([0x0D]) }
        }
        guard isOpen else { throw RigError.notConnected }
        return reply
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
