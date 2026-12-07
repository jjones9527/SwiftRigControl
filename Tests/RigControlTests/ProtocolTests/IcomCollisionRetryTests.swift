import Foundation
import Testing
@testable import RigControl

/// CI-V bus collisions. Hamlib reads a frame to `FD` or `FC`; when the frame that
/// should be the echo of our command ends in `FC` it sleeps 500 ms and resends,
/// up to 20 times (`rigs/icom/frame.c:343-367`, measured against upstream
/// `bdd8272`). A collision in the reply stage is -RIG_EBUSBUSY (`frame.c:523`)
/// with no resend. Mock-tested only.
@Suite struct IcomCollisionRetryTests {

    private static let radio: UInt8 = 0x88   // IC-7100 (echoes every command)
    private static let bcd14074: [UInt8] = [0x00, 0x40, 0x07, 0x14, 0x00]

    private static func frame(to: UInt8, from: UInt8, _ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, to, from] + body + [0xFD])
    }

    private static let echo03 = frame(to: radio, from: 0xE0, [0x03])
    private static let reply03 = frame(to: 0xE0, from: radio, [0x03] + bcd14074)
    /// `FE FE E0 88 FC FD`: the radio's collision answer.
    private static let collision = frame(to: 0xE0, from: radio, [0xFC])
    private static let selectVFOA: [Data] = [
        frame(to: radio, from: 0xE0, [0x07, 0x00]), frame(to: 0xE0, from: radio, [0xFB]),
    ]

    private func connectIC7100() async throws -> (MockTransport, IcomCIVProtocol) {
        let mock = MockTransport()
        let proto = try #require(RadioDefinition.Icom.ic7100().createProtocol(transport: mock) as? IcomCIVProtocol)
        try await mock.open()
        await mock.reset()
        await proto.setCollisionRetryDelay(.zero)
        return (mock, proto)
    }

    private func countOf(_ frame: Data, in writes: [Data]) -> Int { writes.filter { $0 == frame }.count }

    @Test func collisionInEchoStageResendsTheCommand() async throws {
        let (mock, ic7100) = try await connectIC7100()
        await mock.setChunkedResponse(Self.selectVFOA + [Self.collision, Self.echo03, Self.reply03])

        #expect(try await ic7100.getFrequency(vfo: .a) == 14_074_000)
        let read = Data([0xFE, 0xFE, Self.radio, 0xE0, 0x03, 0xFD])
        #expect(countOf(read, in: await mock.recordedWrites) == 2)
    }

    @Test func leadingCollisionByteIsACollisionToo() async throws {
        let (mock, ic7100) = try await connectIC7100()
        await mock.setChunkedResponse(Self.selectVFOA + [Data([0xFC, 0xFD]), Self.echo03, Self.reply03])

        #expect(try await ic7100.getFrequency(vfo: .a) == 14_074_000)
        let read = Data([0xFE, 0xFE, Self.radio, 0xE0, 0x03, 0xFD])
        #expect(countOf(read, in: await mock.recordedWrites) == 2)
    }

    @Test func twentyResendsThenBusy() async throws {
        let (mock, ic7100) = try await connectIC7100()
        // The 21st collision exhausts the budget (`collision_retry++ < 20`).
        await mock.setChunkedResponse(Self.selectVFOA + Array(repeating: Self.collision, count: 21))

        await #expect(throws: RigError.busy) { _ = try await ic7100.getFrequency(vfo: .a) }
        let read = Data([0xFE, 0xFE, Self.radio, 0xE0, 0x03, 0xFD])
        #expect(countOf(read, in: await mock.recordedWrites) == 21)   // 1 send + 20 resends
    }

    /// Pre-v1.5.0 review I1: a queued unkey ends the resends at once instead
    /// of waiting up to 20 × 500 ms behind them.
    @Test func queuedUnkeyStopsTheResends() async throws {
        let (mock, ic7100) = try await connectIC7100()
        let gate = await ic7100.transactionGate
        await gate.acquire()   // the transaction in progress
        let unkey = Task {
            await CATTransactionGate.$unkeying.withValue(true) { await gate.acquire() }
            await gate.release()
        }
        while await !gate.unkeyWaiting { await Task.yield() }
        await mock.setChunkedResponse(Array(repeating: Self.collision, count: 21))

        let read = Data([0xFE, 0xFE, Self.radio, 0xE0, 0x03, 0xFD])
        try await ic7100.sendFrame(try CIVFrame.parse(read))
        await #expect(throws: RigError.busy) { _ = try await ic7100.receiveFrame() }
        #expect(countOf(read, in: await mock.recordedWrites) == 1)

        await gate.release()
        await unkey.value
    }

    @Test func collisionAfterTheEchoIsBusyWithoutResend() async throws {
        let (mock, ic7100) = try await connectIC7100()
        await mock.setChunkedResponse(Self.selectVFOA + [Self.echo03, Self.collision])

        await #expect(throws: RigError.busy) { _ = try await ic7100.getFrequency(vfo: .a) }
        let read = Data([0xFE, 0xFE, Self.radio, 0xE0, 0x03, 0xFD])
        #expect(countOf(read, in: await mock.recordedWrites) == 1)
    }
}
