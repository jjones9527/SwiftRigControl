import Foundation
import Testing
@testable import RigControl

@Suite struct SmartSDRTransactionTests {
    @Test func pttSequenceFinishesBeforeQueuedSliceRead() async throws {
        let (radio, transport) = try await makeRadio()
        let ptt = Task { try await radio.setPTT(true) }
        let paused = await transport.waitForPause()
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(radio)
        let writesWhilePaused = await transport.writes
        await transport.resume()
        try await ptt.value
        #expect(try await frequency.value == 14_074_000)
        #expect(paused && queued)
        #expect(writesWhilePaused == ["C1|dax audio set 3 tx=1\n"])
        // The queued read only drains pushed status: it writes nothing (Hamlib
        // `smartsdr_get_freq` calls `smartsdr_transaction(rig, NULL)`).
        #expect(await transport.writes == [
            "C1|dax audio set 3 tx=1\n", "C2|slice set 2 tx=1\n", "C3|xmit 1\n"
        ])
    }

    @Test func readsDrainPushedStatusWithoutResubscribing() async throws {
        let (radio, transport) = try await makeRadio()
        let clear = Task { try await radio.stopCW() }
        let paused = await transport.waitForPause()
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let mode = Task { try await radio.getMode(vfo: .a) }
        let queued = await waitForQueue(radio)
        let writesWhilePaused = await transport.writes
        await transport.resume()
        try await clear.value
        #expect(try await frequency.value == 14_074_000)
        #expect(try await mode.value == .dataUSB)
        #expect(paused && queued)
        #expect(writesWhilePaused == ["C1|cwx clear\n"])
        // Neither read wrote anything: a second `sub slice` "causes audio
        // problems" (Hamlib smartsdr.c:526), so reads only apply pushed status.
        #expect(await transport.writes == ["C1|cwx clear\n"])
        #expect(await transport.pendingReplyCount == 0)
    }

    @Test func pushedStatusIsAppliedByTheNextRead() async throws {
        let (radio, transport) = try await makeRadio()
        await transport.push("S1|slice 7 RF_frequency=50.100000 mode=FM tx=0\n")
        await transport.push("S1|slice 2 RF_frequency=7.074000 mode=LSB tx=0\n")
        #expect(try await radio.getFrequency(vfo: .a) == 7_074_000)
        #expect(try await radio.getMode(vfo: .a) == .lsb)
        #expect(await transport.writes.isEmpty)
    }

    @Test(arguments: ["rejected", "malformed", "read-error"])
    func failedPTTStopsSequenceAndReleasesGate(failure: String) async throws {
        let (radio, transport) = try await makeRadio(failure: failure)
        let ptt = Task { try await radio.setPTT(true) }
        let paused = await transport.waitForPause()
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(radio)
        await transport.resume()
        await #expect(throws: RigError.self) { try await ptt.value }
        #expect(try await frequency.value == 14_074_000)
        #expect(paused && queued)
        #expect(await transport.writes == ["C1|dax audio set 3 tx=1\n"])
        #expect(await transport.pendingReplyCount == 0)
    }

    @Test func cancelledQueuedCWCallDoesNotAllocateSequenceOrWrite() async throws {
        let (radio, transport) = try await makeRadio()
        let mode = Task { try await radio.setMode(.usb, vfo: .a) }
        let paused = await transport.waitForPause()
        let cancelled = Task { try await radio.stopCW() }
        let queued = await waitForQueue(radio)
        cancelled.cancel()
        await transport.resume()
        try await mode.value
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        try await radio.sendCW("CQ")
        #expect(paused && queued)
        #expect(await transport.writes == ["C1|slice set 2 mode=USB\n", "C2|cwx send \"CQ\"\n"])
    }

    @Test(arguments: [false, true])
    func lifecycleWaitsForPendingReply(reconnect: Bool) async throws {
        let (radio, transport) = try await makeRadio()
        let pending = Task { try await radio.setMode(.usb, vfo: .a) }
        let paused = await transport.waitForPause()
        let lifecycle = Task {
            if reconnect { try await radio.connect() } else { await radio.disconnect() }
        }
        let queued = await waitForQueue(radio)
        let eventsWhilePaused = await transport.lifecycle
        await transport.resume()
        try await pending.value
        try await lifecycle.value
        #expect(paused && queued)
        #expect(eventsWhilePaused == ["open", "flush"])
        #expect(await transport.lifecycle == (reconnect ? ["open", "flush", "open", "flush"] : ["open", "flush", "close"]))
        #expect(await transport.writes == (reconnect ? ["C1|slice set 2 mode=USB\n", "C2|sub slice 2\n"] : ["C1|slice set 2 mode=USB\n"]))
    }

    private func makeRadio(failure: String? = nil) async throws -> (FlexSmartSDRProtocol, PausedSmartSDRTransport) {
        let transport = PausedSmartSDRTransport(failure: failure)
        let radio = FlexSmartSDRProtocol(transport: transport, slice: 2)
        try await radio.connect()
        await transport.resetWrites()
        return (radio, transport)
    }

    private func waitForQueue(_ radio: FlexSmartSDRProtocol) async -> Bool {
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

/// Keeps sequence-tagged replies in FIFO order and mixes selected/other-slice
/// status before subscription replies. A failed read leaves its old reply
/// queued so the next operation must skip that sequence and find its own.
private actor PausedSmartSDRTransport: SerialTransport {
    var isOpen = false
    var writes: [String] = []
    var lifecycle: [String] = []
    var pendingReplyCount: Int { replies.count }
    private var replies: [(sequence: Int, line: String)] = []
    private let failure: String?
    private var paused: CheckedContinuation<Void, Never>?
    private var didPause = false

    init(failure: String?) { self.failure = failure }
    func open() { isOpen = true; lifecycle.append("open") }
    func close() { isOpen = false; lifecycle.append("close") }
    func flush() { replies.removeAll(); lifecycle.append("flush") }
    func setDTR(_ enabled: Bool) {}
    func setRTS(_ enabled: Bool) {}
    func resetWrites() { writes.removeAll() }
    /// Queues a status line the radio pushed on its own (no command, sequence 0).
    func push(_ line: String) { replies.append((0, line)) }
    func write(_ data: Data) throws {
        guard isOpen else { throw RigError.notConnected }
        let command = String(decoding: data, as: UTF8.self)
        writes.append(command)
        let parts = command.split(separator: "|", maxSplits: 1)
        guard parts.count == 2, let sequence = Int(parts[0].dropFirst()) else { throw RigError.invalidResponse }
        if parts[1].hasPrefix("sub slice") {
            replies += [
                (sequence, "S1|slice 7 RF_frequency=50.100000 mode=FM tx=0\n"),
                (sequence, "S1|slice 2 RF_frequency=14.074000 mode=DIGU tx=1\n"),
                (sequence, "S1|interlock state=TRANSMITTING\n")
            ]
        }
        let code = sequence == 1 && failure == "rejected" ? "50001000" :
            (sequence == 1 && failure == "malformed" ? "invalid" : "0")
        replies.append((sequence, "R\(sequence)|\(code)|\n"))
    }
    func read(timeout: TimeInterval) async throws -> Data {
        try await readUntil(terminator: 0x0A, timeout: timeout)
    }
    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        guard let reply = replies.first else { throw RigError.timeout }
        if reply.sequence == 1, !didPause {
            didPause = true
            await withCheckedContinuation { paused = $0 }
            if failure == "read-error" { throw RigError.timeout }
        }
        guard isOpen else { throw RigError.notConnected }
        return Data(replies.removeFirst().line.utf8)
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
