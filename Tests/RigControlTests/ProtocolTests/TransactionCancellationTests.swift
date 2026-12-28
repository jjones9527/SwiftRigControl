import Foundation
import Testing
@testable import RigControl

/// A task cancelled while its command waits for the reply must not leave that
/// reply for the next command (bench 2026-12-10: on an IC-7600 the next one or
/// two commands failed with `invalidResponse`, 30 of 30 trials). Once written,
/// a transaction runs to completion, as Hamlib's do.
@Suite struct TransactionCancellationTests {

    @Test(arguments: [1, 5, 15, 40])
    func icomReadAfterCancelledReadGetsItsOwnReply(cancelAfterMs: Int) async throws {
        let transport = WireTransport(terminator: 0xFD) { written in
            // IC-7600 at 7Ah: ACK a VFO select, answer 03 with 14.074 MHz.
            guard written.count >= 6 else { return nil }
            switch written[4] {
            case 0x07: return [0xFE, 0xFE, 0xE0, 0x7A, 0xFB, 0xFD]
            case 0x03: return [0xFE, 0xFE, 0xE0, 0x7A, 0x03, 0x00, 0x40, 0x07, 0x14, 0x00, 0xFD]
            default: return [0xFE, 0xFE, 0xE0, 0x7A, 0xFB, 0xFD]
            }
        }
        let radio = try #require(
            RadioDefinition.Icom.ic7600().createProtocol(transport: transport) as? IcomCIVProtocol
        )
        try await radio.connect()

        let cancelled = Task { try await radio.getFrequency(vfo: .a) }
        try await Task.sleep(for: .milliseconds(cancelAfterMs))
        cancelled.cancel()
        let first = await cancelled.result

        #expect(try await radio.getFrequency(vfo: .a) == 14_074_000)
        try await radio.setFrequency(7_074_000, vfo: .a)
        #expect(await transport.unreadByteCount == 0)
        // The cancelled read either finished (it had started) or never wrote.
        if case .success(let hz) = first { #expect(hz == 14_074_000) }
    }

    @Test(arguments: [1, 5, 15, 40])
    func kenwoodReadAfterCancelledReadGetsItsOwnReply(cancelAfterMs: Int) async throws {
        let transport = WireTransport(terminator: UInt8(ascii: ";")) { written in
            switch String(decoding: written, as: UTF8.self) {
            case "FA;": return Array("FA00014074000;".utf8)
            case "ID;": return Array("ID019;".utf8)
            // Answered so connect does not sit out a 1 s read timeout.
            case "AI;": return Array("AI0;".utf8)
            default: return nil
            }
        }
        let radio = try #require(
            RadioDefinition.Kenwood.ts2000.createProtocol(transport: transport) as? KenwoodProtocol
        )
        try await radio.connect()
        #expect(await transport.unreadByteCount == 0)

        let cancelled = Task { try await radio.getFrequency(vfo: .a) }
        try await Task.sleep(for: .milliseconds(cancelAfterMs))
        cancelled.cancel()
        _ = await cancelled.result

        #expect(try await radio.getFrequency(vfo: .a) == 14_074_000)
        #expect(await transport.unreadByteCount == 0)
    }

    /// A reply that arrives after its read timed out is discarded before the
    /// next operation writes, as Hamlib flushes before each command
    /// (kenwood.c:400-401 at ba5c3640c), rather than read as the next reply:
    /// here the second read would return the first frequency.
    @Test func kenwoodReplyAfterItsTimeoutIsNotTakenByTheNextRead() async throws {
        let frequencies = ["FA00014074000;", "FA00007074000;"]
        let reads = ReplyCounter()
        let transport = WireTransport(terminator: UInt8(ascii: ";")) { written in
            switch String(decoding: written, as: UTF8.self) {
            case "FA;": return Array(frequencies[min(reads.next(), 1)].utf8)
            case "ID;": return Array("ID019;".utf8)
            case "AI;": return Array("AI0;".utf8)
            default: return nil
            }
        }
        let radio = try #require(
            RadioDefinition.Kenwood.ts2000.createProtocol(transport: transport) as? KenwoodProtocol
        )
        try await radio.connect()

        // The reply comes a full second after the 1 s timeout: a read now
        // looks once more after its deadline, so a margin of 0.1 s let a
        // slow CI runner take the reply in time (run 52203730713).
        await transport.setLatency(.milliseconds(2_000))
        await #expect(throws: RigError.timeout) { try await radio.getFrequency(vfo: .a) }
        await transport.setLatency(.milliseconds(20))
        // Past the late reply's arrival, so it is on the line to be discarded.
        try await Task.sleep(for: .milliseconds(1_200))

        #expect(try await radio.getFrequency(vfo: .a) == 7_074_000)
        #expect(await transport.unreadByteCount == 0)
    }

    @Test func cancellationOutsideATransactionStillStopsAPause() async {
        let pause = Task { try await CATTransactionGate.pause(for: .seconds(10)) }
        pause.cancel()
        await #expect(throws: CancellationError.self) { try await pause.value }
    }

    @Test func cancelledPauseInsideATransactionWaitsItsDuration() async throws {
        let clock = ContinuousClock()
        let start = clock.now
        let pause = Task {
            try await CATTransactionGate.$inTransaction.withValue(true) {
                withUnsafeCurrentTask { $0?.cancel() }
                try await CATTransactionGate.pause(for: .milliseconds(50))
            }
        }
        try await pause.value
        #expect(clock.now - start >= .milliseconds(50))
    }
}

/// A serial line: each reply arrives `latency` after its command and stays
/// buffered until read, and reads poll the buffer every millisecond with
/// ``CATTransactionGate/pause(for:)``, as `IOKitSerialPort` does. A read that
/// stops early leaves the rest of the reply for the next one. Like the port,
/// a read looks once more after its deadline, so a pause that overruns the
/// timeout on a loaded runner does not time out with the reply delivered
/// (CI run 52198943952: the verify `ID019;` after connect's `AI0` was left,
/// and every later reply was taken one command late).
private actor WireTransport: SerialTransport {
    var isOpen = false
    private let terminator: UInt8
    private var latency: Duration
    private let reply: @Sendable ([UInt8]) -> [UInt8]?
    private var inFlight: [(arrives: ContinuousClock.Instant, bytes: [UInt8])] = []
    private var buffer: [UInt8] = []

    init(terminator: UInt8, latency: Duration = .milliseconds(20),
         reply: @escaping @Sendable ([UInt8]) -> [UInt8]?) {
        self.terminator = terminator
        self.latency = latency
        self.reply = reply
    }

    /// Bytes that have arrived or are on their way and nobody has read.
    var unreadByteCount: Int {
        get async {
            try? await Task.sleep(for: latency * 2)
            deliver()
            return buffer.count
        }
    }

    func setLatency(_ latency: Duration) { self.latency = latency }

    func open() { isOpen = true }
    func close() { isOpen = false }
    func flush() { deliver(); buffer.removeAll() }
    func setDTR(_ enabled: Bool) {}
    func setRTS(_ enabled: Bool) {}

    func write(_ data: Data) throws {
        guard isOpen else { throw RigError.notConnected }
        if let bytes = reply(Array(data)) {
            inFlight.append((ContinuousClock.now + latency, bytes))
        }
    }

    func read(timeout: TimeInterval) async throws -> Data {
        try await readUntil(terminator: terminator, timeout: timeout)
    }

    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        let deadline = ContinuousClock.now + .milliseconds(Int(timeout * 1000))
        var frame: [UInt8] = []
        while true {
            let expired = ContinuousClock.now >= deadline
            deliver()
            while !buffer.isEmpty {
                let byte = buffer.removeFirst()
                frame.append(byte)
                if byte == terminator { return Data(frame) }
            }
            if expired { throw RigError.timeout }
            try await CATTransactionGate.pause(for: .milliseconds(1))
        }
    }

    private func deliver() {
        let now = ContinuousClock.now
        while let first = inFlight.first, first.arrives <= now {
            buffer += first.bytes
            inFlight.removeFirst()
        }
    }
}

/// Counts calls from the fake's reply closure, which is not actor-isolated.
private final class ReplyCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    /// Returns 0 on the first call, 1 on the second, and so on.
    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return count - 1
    }
}
