import Foundation
import Testing
@testable import RigControl

@Suite struct YaesuBinaryTransactionTests {
    @Test(arguments: BinaryCATAdapter.allCases)
    func partialStatusReplyFinishesBeforeQueuedQuery(adapter: BinaryCATAdapter) async throws {
        let (radio, transport, gate) = try await makeRadio(adapter)
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let paused = await transport.waitForPause()
        let writesBeforeQueue = await transport.writes
        let flushesBeforeQueue = await transport.flushCount
        let second = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(gate)
        let writesWhilePaused = await transport.writes
        let flushesWhilePaused = await transport.flushCount
        await transport.resume()
        #expect(try await frequency.value == 14_074_000)
        #expect(try await second.value == 14_074_000)
        #expect(paused && queued)
        #expect(writesWhilePaused == writesBeforeQueue)
        #expect(flushesWhilePaused == flushesBeforeQueue)
        #expect(await transport.writes.count == 2 * adapter.writesPerFrequencyRead)
        #expect(await transport.bufferedByteCount == 0)
    }

    @Test func portableACKIsConsumedBeforeQueryFlush() async throws {
        let (radio, transport, gate) = try await makeRadio(.portable, pauseRead: 1)
        let mode = Task { try await radio.setMode(.usb, vfo: .a) }
        let paused = await transport.waitForPause()
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(gate)
        let writesWhilePaused = await transport.writes
        let flushesWhilePaused = await transport.flushCount
        await transport.resume()
        try await mode.value
        #expect(try await frequency.value == 14_074_000)
        #expect(paused && queued)
        #expect(writesWhilePaused == [[1, 0, 0, 0, 0x07]])
        #expect(flushesWhilePaused == 1)
        #expect(await transport.writes == [[1, 0, 0, 0, 0x07], [0, 0, 0, 0, 0x03]])
        #expect(await transport.flushCount == 2)
    }

    @Test func satelliteStateCommitsBeforeQueuedFrequencyRouting() async throws {
        let (radio, transport, gate) = try await makeRadio(.ft847, pauseWrite: 0x4E)
        let ft847 = try #require(radio as? YaesuFT847CAT)
        // setSplit composes the satellite helper while retaining the gate.
        let satellite = Task { try await ft847.setSplit(true) }
        let paused = await transport.waitForPause()
        let frequency = Task { try await radio.getFrequency(vfo: .b) }
        let queued = await waitForQueue(gate)
        let writesWhilePaused = await transport.writes
        await transport.resume()
        try await satellite.value
        #expect(try await frequency.value == 14_074_000)
        #expect(paused && queued)
        #expect(writesWhilePaused == [[0, 0, 0, 0, 0x4E]])
        #expect(await ft847.isSatelliteModeEnabled)
        #expect(await transport.writes == [[0, 0, 0, 0, 0x4E], [0, 0, 0, 0, 0x23]])
    }

    @Test func ft920ModeAndFilterWritesStayTogether() async throws {
        let (radio, transport, gate) = try await makeRadio(.ft920, pauseWrite: 0x0C)
        let mode = Task { try await radio.setMode(.usb, vfo: .b) }
        let paused = await transport.waitForPause()
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(gate)
        await transport.resume()
        try await mode.value
        #expect(try await frequency.value == 14_074_000)
        #expect(paused && queued)
        #expect(await transport.writes == [
            [0, 0, 0, 0x81, 0x0C], [0, 0, 0, 0x80, 0x8C], [0, 0, 0, 3, 0x10]
        ])
    }

    @Test(arguments: [false, true])
    func clarifierEnableAndOffsetWritesStayTogether(transmit: Bool) async throws {
        let (radio, transport, gate) = try await makeRadio(.ft1000mp, pauseWrite: 0x09)
        let ft1000 = try #require(radio as? YaesuFT1000MPCAT)
        let clarifier = Task {
            let state = RITXITState(enabled: true, offset: 1_230)
            if transmit { try await ft1000.setXIT(state) } else { try await ft1000.setRIT(state) }
        }
        let paused = await transport.waitForPause()
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(gate)
        await transport.resume()
        try await clarifier.value
        #expect(try await frequency.value == 14_074_000)
        #expect(paused && queued)
        #expect(await transport.writes == [
            [0, 0, 0, transmit ? 0x81 : 1, 0x09], [0x23, 1, 0, 0xFF, 0x09], [0, 0, 0, 3, 0x10]
        ])
    }

    @Test(arguments: BinaryCATAdapter.allCases)
    func readFailureReleasesGateAndNextQueryFlushesRemainder(adapter: BinaryCATAdapter) async throws {
        let (radio, transport, gate) = try await makeRadio(adapter, failRead: true)
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let paused = await transport.waitForPause()
        let second = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(gate)
        await transport.resume()
        await #expect(throws: RigError.self) { _ = try await frequency.value }
        #expect(try await second.value == 14_074_000)
        #expect(paused && queued)
        #expect(await transport.bufferedByteCount == 0)
    }

    @Test(arguments: BinaryCATAdapter.allCases)
    func cancelledQueuedCallDoesNotFlushOrWrite(adapter: BinaryCATAdapter) async throws {
        let (radio, transport, gate) = try await makeRadio(adapter)
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let paused = await transport.waitForPause()
        let cancelled = Task { try await radio.getFrequency(vfo: .b) }
        let queued = await waitForQueue(gate)
        cancelled.cancel()
        let flushesBeforeResume = await transport.flushCount
        await transport.resume()
        _ = try await frequency.value
        await #expect(throws: CancellationError.self) { _ = try await cancelled.value }
        #expect(paused && queued)
        #expect(await transport.writes.count == adapter.writesPerFrequencyRead)
        // Only the first call's own status query (after the FT-100's flags read) flushes.
        #expect(await transport.flushCount == flushesBeforeResume + adapter.writesPerFrequencyRead - 1)
        #expect(try await radio.getFrequency(vfo: .a) == 14_074_000)
    }

    @Test(arguments: BinaryCATAdapter.allCases, [false, true])
    func lifecycleWaitsForPendingReply(adapter: BinaryCATAdapter, reconnect: Bool) async throws {
        let (radio, transport, gate) = try await makeRadio(adapter)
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
        #expect(eventsWhilePaused == ["open"])
        #expect(await transport.lifecycle == (reconnect ? ["open", "open"] : ["open", "close"]))
    }

    private func makeRadio(_ adapter: BinaryCATAdapter, pauseRead: Int = 2,
                           pauseWrite: UInt8? = nil, failRead: Bool = false) async throws
        -> (any CATProtocol, PausedBinaryCATTransport, CATTransactionGate) {
        let transport = PausedBinaryCATTransport(adapter: adapter, pauseRead: pauseRead,
                                                pauseWrite: pauseWrite, failRead: failRead)
        let radio: any CATProtocol
        let gate: CATTransactionGate
        switch adapter {
        case .portable:
            let instance = YaesuPortableCAT(transport: transport, capabilities: .full)
            radio = instance
            gate = await instance.transactionGate
        case .ft100:
            let instance = YaesuFT100CAT(transport: transport, capabilities: .full)
            radio = instance
            gate = await instance.transactionGate
        case .ft847:
            let instance = YaesuFT847CAT(transport: transport, capabilities: .full)
            radio = instance
            gate = await instance.transactionGate
        case .ft1000mp, .ft920:
            let instance = YaesuFT1000MPCAT(transport: transport, capabilities: .full,
                                           family: adapter == .ft920 ? .ft920 : .ft1000mp)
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

enum BinaryCATAdapter: CaseIterable, Sendable {
    case portable, ft100, ft847, ft1000mp, ft920

    /// Frames a `getFrequency(vfo: .a)` sends: the FT-100 reads its flags
    /// block for the selected VFO first (YaesuFT100CAT+VFOSelection).
    var writesPerFrequencyRead: Int { self == .ft100 ? 2 : 1 }

    var status: Data {
        if self == .portable || self == .ft847 { return Data([0x01, 0x40, 0x74, 0x00, 0x01]) }
        var bytes = [UInt8](repeating: 0, count: self == .ft920 ? 28 : 32)
        let raw: UInt64 = self == .ft100 ? 14_074_000 * 4 / 5 : (self == .ft920 ? 14_074_000 : 14_074_000 * 16 / 10)
        for i in 0..<4 { bytes[1 + i] = UInt8((raw >> ((3 - i) * 8)) & 0xFF) }
        return Data(bytes)
    }
}

/// Uses the real readExact accumulator with one-byte fragments. Input flushes
/// discard buffered replies, just as they do on an actual serial transport.
private actor PausedBinaryCATTransport: SerialTransport {
    var isOpen = false
    var writes: [[UInt8]] = []
    var lifecycle: [String] = []
    var flushCount = 0
    var bufferedByteCount: Int { buffer.count }
    private let adapter: BinaryCATAdapter
    private let pauseRead: Int
    private let pauseWrite: UInt8?
    private let failRead: Bool
    private var buffer = Data()
    private var readCount = 0
    private var didPause = false
    private var paused: CheckedContinuation<Void, Never>?

    init(adapter: BinaryCATAdapter, pauseRead: Int, pauseWrite: UInt8?, failRead: Bool) {
        self.adapter = adapter
        self.pauseRead = pauseRead
        self.pauseWrite = pauseWrite
        self.failRead = failRead
    }
    func open() { isOpen = true; lifecycle.append("open") }
    func close() { isOpen = false; lifecycle.append("close") }
    func flush() { buffer.removeAll(); flushCount += 1 }
    func setDTR(_ enabled: Bool) {}
    func setRTS(_ enabled: Bool) {}
    func write(_ data: Data) async throws {
        guard isOpen else { throw RigError.notConnected }
        writes.append(Array(data))
        let opcode = data.last!
        if opcode == pauseWrite, !didPause {
            didPause = true
            await withCheckedContinuation { paused = $0 }
        }
        switch opcode {
        case 0x03, 0x13, 0x23, 0x10: buffer.append(adapter.status)
        case 0xFA where adapter == .ft100: buffer.append(Data(count: 8))  // flags: VFO A
        default:
            if adapter == .portable { buffer.append(0) }
        }
    }
    func read(timeout: TimeInterval) async throws -> Data {
        readCount += 1
        if pauseWrite == nil, readCount == pauseRead, !didPause {
            didPause = true
            await withCheckedContinuation { paused = $0 }
            if failRead { throw RigError.timeout }
        }
        guard isOpen else { throw RigError.notConnected }
        guard !buffer.isEmpty else { throw RigError.timeout }
        // One byte per read forces all fixed-length queries to suspend
        // repeatedly through the production readExact implementation.
        return Data([buffer.removeFirst()])
    }
    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        throw RigError.invalidResponse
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
