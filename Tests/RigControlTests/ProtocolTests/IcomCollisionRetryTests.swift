import Foundation
import Testing
@testable import RigControl

/// CI-V bus collisions. Hamlib reads a frame to `FD` or `FC`; when the frame that
/// should be the echo of our command ends in `FC` it sleeps 500 ms and resends,
/// up to 20 times (`rigs/icom/frame.c:379-393` at `ba5c3640c`). A collision in
/// the reply stage is -RIG_EBUSBUSY (`frame.c:560-563`) with no resend. Hamlib
/// runs the echo stage only once the link has echoed (`frame.c:303`,
/// `455-459`); the select before each read here is echoed, so the read's echo
/// stage runs. Mock-tested only.
///
/// These cover one try (`icom_one_transaction`), so transaction retries are
/// off here; `IcomTransactionRetryTests` covers `icom_transaction` resending
/// the whole exchange after `.busy`.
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
    /// `07 00`, its echo first, then the ACK.
    private static let selectVFOA: [Data] = [
        frame(to: radio, from: 0xE0, [0x07, 0x00]), frame(to: 0xE0, from: radio, [0xFB]),
    ]

    private func connectIC7100() async throws -> (MockTransport, IcomCIVProtocol) {
        let mock = MockTransport()
        let proto = try #require(RadioDefinition.Icom.ic7100().createProtocol(transport: mock) as? IcomCIVProtocol)
        try await mock.open()
        await mock.reset()
        await proto.setCollisionRetryDelay(.zero)
        await proto.setExchangeRetries(0)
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

    // MARK: - Links that do not echo

    private static let read03 = Data([0xFE, 0xFE, radio, 0xE0, 0x03, 0xFD])
    private static let unechoedSelectVFOA: [Data] = [frame(to: 0xE0, from: radio, [0xFB])]

    /// The IC-7100 definition expects an echo, but on this link the select's
    /// ACK came without one, so a collision in the read's reply is busy at
    /// once (`frame.c:560-563`) rather than resent up to 20 times.
    @Test func collisionOnANonEchoingLinkIsBusyWithoutResend() async throws {
        let (mock, ic7100) = try await connectIC7100()
        await mock.setChunkedResponse(Self.unechoedSelectVFOA + [Self.collision])

        await #expect(throws: RigError.busy) { _ = try await ic7100.getFrequency(vfo: .a) }
        #expect(countOf(Self.read03, in: await mock.recordedWrites) == 1)
        #expect(await ic7100.linkEchoes == false)
    }

    /// Before any command has been answered the link is unknown; Hamlib starts
    /// with `serial_USB_echo_off = -1` (`icom.c:681`), which skips the echo
    /// stage, so a first-command collision is busy too.
    @Test func collisionBeforeTheLinkHasEchoedIsBusyWithoutResend() async throws {
        let (mock, ic7100) = try await connectIC7100()
        await mock.setChunkedResponse([Self.collision])

        try await ic7100.sendFrame(try CIVFrame.parse(Self.read03))
        await #expect(throws: RigError.busy) { _ = try await ic7100.receiveFrame() }
        #expect(countOf(Self.read03, in: await mock.recordedWrites) == 1)
        #expect(await ic7100.linkEchoes == nil)
    }

    /// A link that stops echoing (echo turned off mid-session) is relearned
    /// from the next reply, and one that starts echoing again resumes resends.
    @Test func linkEchoStateFollowsTheLatestReply() async throws {
        let (mock, ic7100) = try await connectIC7100()
        await mock.setChunkedResponse(Self.selectVFOA + [Self.echo03, Self.reply03])
        _ = try await ic7100.getFrequency(vfo: .a)
        #expect(await ic7100.linkEchoes == true)

        await mock.setChunkedResponse(Self.unechoedSelectVFOA + [Self.reply03])
        _ = try await ic7100.getFrequency(vfo: .a)
        #expect(await ic7100.linkEchoes == false)

        await mock.setChunkedResponse(Self.selectVFOA + [Self.collision, Self.echo03, Self.reply03])
        #expect(try await ic7100.getFrequency(vfo: .a) == 14_074_000)
        #expect(await ic7100.linkEchoes == true)
    }

    /// A reconnect forgets what the previous link did.
    @Test func connectForgetsTheLinkEchoState() async throws {
        let (mock, ic7100) = try await connectIC7100()
        await mock.setChunkedResponse(Self.unechoedSelectVFOA + [Self.reply03])
        _ = try await ic7100.getFrequency(vfo: .a)
        #expect(await ic7100.linkEchoes == false)

        try await ic7100.connect()
        #expect(await ic7100.linkEchoes == nil)
    }
}
