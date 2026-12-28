import Foundation
import Testing
@testable import RigControl

@Suite struct KenwoodHandheldTransactionTests {
    @Test(arguments: [HandheldAdapter.thd72, .tm])
    func packedRecordEditsPreserveBothChanges(adapter: HandheldAdapter) async throws {
        let (radio, transport, gate) = try await makeRadio(adapter)
        let original = await transport.record(band: 0)
        let frequency = Task { try await radio.setFrequency(147_500_000, vfo: .a) }
        let paused = await transport.waitForPausedRead()
        let mode = Task { try await radio.setMode(.am, vfo: .a) }
        let queued = await waitForQueue(gate)
        let writesWhilePaused = await transport.writes
        await transport.resumeRead()
        try await frequency.value
        try await mode.value

        let frequencyRecord = adapter.replacingFrequency(original, with: "0147500000")
        let finalRecord = adapter.replacingMode(frequencyRecord, with: "2")
        #expect(paused && queued)
        #expect(writesWhilePaused == ["FO 0\r"])
        #expect(await transport.record(band: 0) == finalRecord)
        #expect(await transport.writes == ["FO 0\r", frequencyRecord + "\r", "FO 0\r", finalRecord + "\r"])
    }

    @Test(arguments: HandheldAdapter.allCases)
    func ordinaryQueriesWaitForPendingReply(adapter: HandheldAdapter) async throws {
        let (radio, transport, gate) = try await makeRadio(adapter)
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let paused = await transport.waitForPausedRead()
        let mode = Task { try await radio.getMode(vfo: .b) }
        let queued = await waitForQueue(gate)
        let writesWhilePaused = await transport.writes
        await transport.resumeRead()
        #expect(try await frequency.value == 146_000_000)
        #expect(try await mode.value == .fm)
        #expect(paused && queued)
        #expect(writesWhilePaused == [adapter.frequencyQuery])
        #expect(await transport.writes == [adapter.frequencyQuery, adapter.modeQuery])
    }

    @Test(arguments: [HandheldAdapter.thd72, .tm], ["malformed", "wrong-band", "read-error"])
    func failedRecordReadDoesNotWriteAndReleasesGate(adapter: HandheldAdapter, failure: String) async throws {
        let (radio, transport, gate) = try await makeRadio(adapter, failure: failure)
        let edit = Task { try await radio.setFrequency(147_500_000, vfo: .a) }
        let paused = await transport.waitForPausedRead()
        let mode = Task { try await radio.getMode(vfo: .b) }
        let queued = await waitForQueue(gate)
        await transport.resumeRead()
        await #expect(throws: RigError.self) { try await edit.value }
        #expect(try await mode.value == .fm)
        #expect(paused && queued)
        #expect(await transport.writes == ["FO 0\r", "FO 1\r"])
    }

    @Test func thd74FrequencyEditFinishesBeforeBandModeSelection() async throws {
        let (radio, transport, gate) = try await makeRadio(.thd74)
        let original = await transport.record(band: 0)
        let edit = Task { try await radio.setFrequency(147_500_000, vfo: .a) }
        let paused = await transport.waitForPausedRead()
        let mode = Task { try await radio.setMode(.usb, vfo: .b) }
        let queued = await waitForQueue(gate)
        await transport.resumeRead()
        try await edit.value
        try await mode.value
        let modified = HandheldAdapter.thd74.replacingFrequency(original, with: "0147500000")
        #expect(paused && queued)
        #expect(await transport.writes == ["FO 0\r", modified + "\r", "MD 1,4\r"])
    }

    @Test func pttBandSelectionAndTransmitStayTogether() async throws {
        let (radio, transport, gate) = try await makeRadio(.thd72, pauseCommand: "BC 0\r")
        let ptt = Task { try await radio.setPTT(true) }
        let paused = await transport.waitForPausedRead()
        let selection = Task { try await radio.selectVFO(.b) }
        let queued = await waitForQueue(gate)
        let writesWhilePaused = await transport.writes
        await transport.resumeRead()
        try await ptt.value
        try await selection.value
        #expect(paused && queued)
        #expect(writesWhilePaused == ["BC 0\r"])
        #expect(await transport.writes == ["BC 0\r", "TX\r", "BC 1\r"])
    }

    /// TH-D72 bench 2026-12-10: TX and RX are acknowledged (`TX 0`, `RX`).
    /// Through v1.4.1 neither ack was read and the unkey sent `BC 0` while
    /// transmitting (answered `N`), so the next command read a stale reply:
    /// `BY 0` after an unkey failed with "Radio rejected BY 0".
    @Test func commandAfterAPTTCycleReadsItsOwnReply() async throws {
        let (radio, transport, _) = try await makeRadio(.thd72)
        let thd72 = try #require(radio as? THD72Protocol)
        try await radio.setPTT(true)
        try await radio.setPTT(false)
        #expect(try await thd72.getBusy(vfo: .a) == false)
        #expect(await transport.writes == ["BC 0\r", "TX\r", "RX\r", "BY 0\r"])
        #expect(await transport.pendingReplyCount == 0)
    }

    @Test func splitBandSetupStaysTogether() async throws {
        let (radio, transport, gate) = try await makeRadio(.thd72, pauseCommand: "VMC 0,0\r")
        let thd72 = try #require(radio as? THD72Protocol)
        let split = Task { try await thd72.setSplit(true) }
        let paused = await transport.waitForPausedRead()
        let selection = Task { try await radio.selectVFO(.a) }
        let queued = await waitForQueue(gate)
        await transport.resumeRead()
        try await split.value
        try await selection.value
        #expect(paused && queued)
        #expect(await transport.writes == ["VMC 0,0\r", "VMC 1,0\r", "BC 1\r", "BC 0\r"])
    }

    @Test func busyReadDrainsUnsolicitedLinesBeforeNextQuery() async throws {
        let (radio, transport, gate) = try await makeRadio(.thd72, pauseCommand: "BY 1\r")
        let thd72 = try #require(radio as? THD72Protocol)
        let busy = Task { try await thd72.getBusy(vfo: .b) }
        let paused = await transport.waitForPausedRead()
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let queued = await waitForQueue(gate)
        let writesWhilePaused = await transport.writes
        await transport.resumeRead()
        #expect(try await busy.value)
        #expect(try await frequency.value == 146_000_000)
        #expect(paused && queued)
        #expect(writesWhilePaused == ["BY 1\r"])
        #expect(await transport.writes == ["BY 1\r", "FO 0\r"])
        #expect(await transport.pendingReplyCount == 0)
    }

    @Test(arguments: HandheldAdapter.allCases)
    func cancelledQueuedCallDoesNotWrite(adapter: HandheldAdapter) async throws {
        let (radio, transport, gate) = try await makeRadio(adapter)
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let paused = await transport.waitForPausedRead()
        let cancelled = Task { try await radio.getMode(vfo: .b) }
        let queued = await waitForQueue(gate)
        cancelled.cancel()
        await transport.resumeRead()
        _ = try await frequency.value
        await #expect(throws: CancellationError.self) { _ = try await cancelled.value }
        #expect(paused && queued)
        #expect(await transport.writes == [adapter.frequencyQuery])
        #expect(try await radio.getMode(vfo: .b) == .fm)
    }

    @Test(arguments: HandheldAdapter.allCases, [false, true])
    func lifecycleWaitsForPendingReply(adapter: HandheldAdapter, reconnect: Bool) async throws {
        let (radio, transport, gate) = try await makeRadio(adapter)
        let frequency = Task { try await radio.getFrequency(vfo: .a) }
        let paused = await transport.waitForPausedRead()
        let lifecycle = Task {
            if reconnect { try await radio.connect() } else { await radio.disconnect() }
        }
        let queued = await waitForQueue(gate)
        let eventsWhilePaused = await transport.lifecycle
        await transport.resumeRead()
        #expect(try await frequency.value == 146_000_000)
        try await lifecycle.value
        #expect(paused && queued)
        // Each operation flushes stale input first, the read and a reconnect
        // included (kenwood.c:400-401, as Hamlib's handheld backends).
        let connected = ["open", "flush", "flush"]
        #expect(eventsWhilePaused == connected)
        #expect(await transport.lifecycle == connected + (reconnect ? ["flush", "open", "flush"] : ["close"]))
    }

    private func makeRadio(_ adapter: HandheldAdapter, failure: String? = nil, pauseCommand: String? = nil) async throws
        -> (any CATProtocol, PausedHandheldTransport, CATTransactionGate) {
        let transport = PausedHandheldTransport(adapter: adapter, failure: failure, pauseCommand: pauseCommand)
        let radio: any CATProtocol
        let gate: CATTransactionGate
        switch adapter {
        case .thd72, .thd74:
            let instance = THD72Protocol(transport: transport, capabilities: .full,
                family: adapter == .thd72 ? .thd72 : .thd74)
            radio = instance
            gate = await instance.transactionGate
        case .tm:
            let instance = TMFamilyCAT(transport: transport, capabilities: .full)
            radio = instance
            gate = await instance.transactionGate
        case .thf:
            let instance = THFamilyCAT(transport: transport, capabilities: .full)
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

enum HandheldAdapter: CaseIterable, Sendable {
    case thd72, thd74, tm, thf

    var frequencyQuery: String { self == .thf ? "FQ\r" : "FO 0\r" }
    var modeQuery: String {
        switch self {
        case .thd72, .tm: "FO 1\r"
        case .thd74: "MD 1\r"
        case .thf: "MD\r"
        }
    }
    func initialRecord(band: Int) -> String {
        if self == .tm { return "FO \(band),0146000000,5,1,0,1,0,1,08,09,023,00600000,0" }
        // Fixed-position layout as consumed by THD72Protocol, with nonzero
        // unrelated fields to detect accidental record replacement.
        var chars = Array("FO \(band),0146000000,5,1,0,1,0,1,08,09,023,00600000,0")
        while chars.count < (self == .thd74 ? 72 : 52) { chars.append("0") }
        chars[self == .thd74 ? 31 : 51] = "0"
        return String(chars)
    }
    func replacingFrequency(_ record: String, with digits: String) -> String {
        var chars = Array(record)
        chars.replaceSubrange(5..<15, with: digits)
        return String(chars)
    }
    func replacingMode(_ record: String, with digit: String) -> String {
        if self == .tm {
            var fields = record.dropFirst(3).split(separator: ",").map(String.init)
            fields[12] = digit
            return "FO " + fields.joined(separator: ",")
        }
        var chars = Array(record)
        chars[self == .thd74 ? 31 : 51] = Character(digit)
        return String(chars)
    }
}

/// Captures replies when commands are written, so overlapping reads would
/// consume each other's responses and packed edits would use stale snapshots.
private actor PausedHandheldTransport: SerialTransport {
    var isOpen = false
    var writes: [String] = []
    var lifecycle: [String] = []
    var pendingReplyCount: Int { replies.count }
    private var records: [Int: String]
    private var replies: [(command: String, reply: String)] = []
    private let pauseCommand: String
    private let failure: String?
    private var didPause = false
    private var paused: CheckedContinuation<Void, Never>?

    init(adapter: HandheldAdapter, failure: String?, pauseCommand: String?) {
        records = [0: adapter.initialRecord(band: 0), 1: adapter.initialRecord(band: 1)]
        self.pauseCommand = pauseCommand ?? adapter.frequencyQuery
        self.failure = failure
    }
    func record(band: Int) -> String { records[band]! }
    func open() { isOpen = true; lifecycle.append("open") }
    func close() { isOpen = false; lifecycle.append("close") }
    func flush() { replies.removeAll(); lifecycle.append("flush") }
    func setDTR(_ enabled: Bool) {}
    func setRTS(_ enabled: Bool) {}
    func write(_ data: Data) throws {
        guard isOpen else { throw RigError.notConnected }
        let command = String(decoding: data, as: UTF8.self)
        writes.append(command)
        let body = String(command.dropLast())
        let reply: String
        if body == "FO 0" || body == "FO 1" {
            reply = records[body == "FO 0" ? 0 : 1]!
        } else if body.hasPrefix("FO "), body.contains(",") {
            let band = body.dropFirst(3).first == "1" ? 1 : 0
            records[band] = body
            reply = body
        } else if body == "FQ" {
            reply = "FQ 00146000000,0"
        } else if body == "MD" {
            reply = "MD 0"
        } else if body == "MD 1" {
            reply = "MD 1,0"
        } else if body == "BY 0" {
            reply = "BY 0,0"
        } else if body == "BY 1" {
            replies.append((command, "$GPGGA,unsolicited\r"))
            reply = "BY 1,1"
        } else if body == "TX" {
            reply = "TX 0"   // TH-D72 bench 2026-12-10
        } else if body == "RX" {
            reply = "RX"
        } else {
            reply = body
        }
        replies.append((command, reply + "\r"))
    }
    func read(timeout: TimeInterval) async throws -> Data {
        try await readUntil(terminator: 0x0D, timeout: timeout)
    }
    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        guard !replies.isEmpty else { throw RigError.timeout }
        let next = replies.removeFirst()
        if next.command == pauseCommand, !didPause {
            didPause = true
            await withCheckedContinuation { paused = $0 }
            switch failure {
            case "malformed": return Data("FO 0,invalid\r".utf8)
            case "wrong-band": return Data((records[1]! + "\r").utf8)
            case "read-error": throw RigError.timeout
            default: break
            }
        }
        guard isOpen else { throw RigError.notConnected }
        return Data(next.reply.utf8)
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
