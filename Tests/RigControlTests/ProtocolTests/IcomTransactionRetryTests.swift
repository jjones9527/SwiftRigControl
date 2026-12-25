import Foundation
import Testing
@testable import RigControl

/// Hamlib's `icom_transaction` (`rigs/icom/frame.c:658-697` at `ba5c3640c`):
/// one CI-V exchange is written again, after 100 ms, up to `rigport.retry`
/// (3) more times, unless it ended in RIG_OK, a NAK or a bus error.
///
/// The garbled frames are the IC-7100 bench trace of 2026-12-25 (CI-V
/// transceive on, VFO dial turning, `frequency()` + `isPTTEnabled()` every
/// 250 ms). Mock-tested only.
@Suite struct IcomTransactionRetryTests {

    private static let ic7100: UInt8 = 0x88
    private static let ic7600: UInt8 = 0x7A

    private static func frame(_ bytes: [UInt8]) -> Data { Data([0xFE, 0xFE] + bytes + [0xFD]) }

    // `1C 00` (PTT read) on the IC-7100: the command, its echo, the reply (off).
    private static let readPTT = frame([ic7100, 0xE0, 0x1C, 0x00])
    private static let pttOff = frame([0xE0, ic7100, 0x1C, 0x00, 0x00])
    /// The radio's transceive frame for 7.093 MHz.
    private static let transceive = frame([0x00, ic7100, 0x00, 0x00, 0x30, 0x09, 0x07, 0x00])
    /// The radio's jam after a collision, then its transceive frame again.
    private static let jam = Data([0xFC, 0xFC, 0xFC, 0xFC, 0xFC]) + transceive

    /// An IC-7100 whose link has echoed once (one clean `1C 00` exchange).
    private func echoingIC7100() async throws -> (MockTransport, IcomCIVProtocol) {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7100())
        await mock.setChunkedResponse([Self.readPTT, Self.pttOff])
        #expect(try await radio.getPTT() == false)
        #expect(await radio.linkEchoes == true)
        await mock.reset()
        return (mock, radio)
    }

    private func connect(_ definition: RadioDefinition) async throws -> (MockTransport, IcomCIVProtocol) {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? IcomCIVProtocol)
        try await mock.open()
        await mock.reset()
        await radio.setExchangeRetryDelay(.zero)
        await radio.setCollisionRetryDelay(.zero)
        return (mock, radio)
    }

    private func count(_ frame: Data, in mock: MockTransport) async -> Int {
        await mock.recordedWrites.filter { $0 == frame }.count
    }

    // MARK: - The bench cases

    /// A collision garbles the echo of `1C 00`. Through v1.6.0 each threw
    /// `invalidResponse`; Hamlib's read fails with -RIG_EPROTO
    /// (`frame.c:775-778`), and the exchange is written again.
    @Test(arguments: [
        [0xFE, 0x8E, 0xFE, 0x88, 0xE0, 0x1C, 0x00, 0xFD],
        [0x05, 0x07, 0x00, 0x0D, 0x0C, 0x1C, 0x00, 0xFD],
        [0x88, 0x00, 0xFE, 0x88, 0xE0, 0x1C, 0x00, 0xFD],
    ] as [[UInt8]])
    func garbledEchoIsRetried(_ garbled: [UInt8]) async throws {
        let (mock, radio) = try await echoingIC7100()
        await mock.setChunkedResponse([Data(garbled), Self.readPTT, Self.pttOff])

        #expect(try await radio.getPTT() == false)
        #expect(await count(Self.readPTT, in: mock) == 2)
        #expect(await radio.linkEchoes == true)
    }

    /// A good echo, then the radio's jam where the reply belongs: `.busy`
    /// (-RIG_BUSBUSY, `frame.c:560-563`), which `icom_transaction` retries.
    @Test func jamInTheReplyIsRetried() async throws {
        let (mock, radio) = try await echoingIC7100()
        await mock.setChunkedResponse([Self.readPTT, Self.jam, Self.readPTT, Self.pttOff])

        #expect(try await radio.getPTT() == false)
        #expect(await count(Self.readPTT, in: mock) == 2)
    }

    /// Transceive frames where the ACK to `07 00` belongs are skipped, never
    /// taken as the reply. Through v1.6.0, once they outran the skip budget
    /// and the timeout, one was returned: "Radio rejected VFO selection".
    /// Hamlib skips them (`frame.c:465-469`) and times out (`613-628`),
    /// which it retries.
    @Test func transceiveFramesInTheReplyAreNeverTheReply() async throws {
        let (mock, radio) = try await echoingIC7100()
        await radio.setResponseTimeout(0)   // the skip deadline has passed
        let selectA = Self.frame([Self.ic7100, 0xE0, 0x07, 0x00])
        let ack = Self.frame([0xE0, Self.ic7100, 0xFB])
        let seen = FrameLog()
        await radio.setAsyncFrameHandler { await seen.append($0) }
        await mock.setChunkedResponse(
            [selectA] + Array(repeating: Self.transceive, count: 8) + [selectA, ack])

        try await radio.selectVFO(.a)
        #expect(await count(selectA, in: mock) == 2)
        #expect(await seen.frames.count == 8)   // all reach the handler; the eighth ended the first try
    }

    // MARK: - Budget and stop conditions

    /// Retry 3 (`ic7100.c:241`): four writes, then the last try's error.
    @Test func theBudgetIsFourWritesThenTheLastError() async throws {
        let (mock, radio) = try await echoingIC7100()
        await mock.setChunkedResponse(Array(repeating: [Self.readPTT, Self.jam], count: 5).flatMap { $0 })

        await #expect(throws: RigError.busy) { _ = try await radio.getPTT() }
        #expect(await count(Self.readPTT, in: mock) == 4)
    }

    /// A reply timeout is retried on a link without an echo (-RIG_ETIMEOUT).
    @Test func aTimeoutIsRetriedAndStaysATimeout() async throws {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7600())
        await mock.setShouldThrowOnRead(true)

        await #expect(throws: RigError.timeout) { try await radio.setSplit(true) }
        let split = Self.frame([Self.ic7600, 0xE0, 0x0F, 0x01])
        #expect(await count(split, in: mock) == 4)
    }

    /// A set whose ACK was lost is written again, as Hamlib does.
    @Test func aSetWhoseAckWasLostIsWrittenAgain() async throws {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7600())
        await radio.setResponseTimeout(0)
        let others = Self.frame([0x00, Self.ic7600, 0x00, 0x00, 0x30, 0x09, 0x07, 0x00])
        let ack = Self.frame([0xE0, Self.ic7600, 0xFB])
        await mock.setChunkedResponse(Array(repeating: others, count: 9) + [ack])

        try await radio.setSplit(true)
        let split = Self.frame([Self.ic7600, 0xE0, 0x0F, 0x01])
        #expect(await count(split, in: mock) == 2)
        // The port is flushed before the resend, so a late reply to the
        // first write is not read as the reply to the second.
        #expect(await mock.recordedOperations == [.write(split), .flush, .write(split)])
    }

    /// A NAK ends the exchange (-RIG_ERJCTED, `frame.c:677`).
    @Test func aNakIsNotRetried() async throws {
        let (mock, radio) = try await echoingIC7100()
        let split = Self.frame([Self.ic7100, 0xE0, 0x0F, 0x01])
        await mock.setChunkedResponse([split, Self.frame([0xE0, Self.ic7100, 0xFA])])

        await #expect(throws: RigError.self) { try await radio.setSplit(true) }
        #expect(await count(split, in: mock) == 1)
    }

    /// No echo at all on a link that echoes is -RIG_BUSERROR
    /// (`frame.c:318-323`), which is not retried.
    @Test func aMissingEchoIsNotRetried() async throws {
        let (mock, radio) = try await echoingIC7100()
        await mock.setShouldThrowOnRead(true)

        await #expect(throws: RigError.timeout) { _ = try await radio.getPTT() }
        #expect(await count(Self.readPTT, in: mock) == 1)
    }

    /// A clean exchange writes once and flushes nothing.
    @Test func aCleanExchangeWritesOnce() async throws {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7600())
        try await radio.setSplit(true)
        #expect(await mock.recordedOperations == [.write(Self.frame([Self.ic7600, 0xE0, 0x0F, 0x01]))])
    }

    /// In the reply stage an `FE` frame for another command is skipped, as
    /// Hamlib does (`frame.c:483-491`), rather than resending.
    @Test func aForeignGarbleInTheReplyIsSkipped() async throws {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7600())
        let readPTT = Self.frame([Self.ic7600, 0xE0, 0x1C, 0x00])
        await mock.setChunkedResponse([
            Data([0xFE, 0x94, 0xFE, 0xE0, 0x7A, 0x03, 0x00, 0xFD]),
            Self.frame([0xE0, Self.ic7600, 0x1C, 0x00, 0x01]),
        ])
        #expect(try await radio.getPTT() == true)
        #expect(await count(readPTT, in: mock) == 1)
    }

    /// A receive with no write waiting for its reply never resends.
    @Test func aReceiveAfterTheExchangeEndedDoesNotResend() async throws {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7600())
        try await radio.setSplit(true)
        await mock.reset()
        await mock.setShouldThrowOnRead(true)

        await #expect(throws: RigError.timeout) { _ = try await radio.receiveFrame() }
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// Cancelling the task stops the retries at the next pause.
    @Test func cancellationStopsTheRetries() async throws {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7600())
        await radio.setExchangeRetryDelay(.milliseconds(200))
        await mock.setShouldThrowOnRead(true)
        let task = Task { try await radio.setSplit(true) }
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while await mock.recordedWrites.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(1))
        }
        task.cancel()

        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await mock.recordedWrites.count == 1)
    }

    /// A queued unkey ends the retries, as it ends collision resends.
    @Test func aQueuedUnkeyStopsTheRetries() async throws {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7600())
        let gate = await radio.transactionGate
        await gate.acquire()
        let unkey = Task {
            await CATTransactionGate.$unkeying.withValue(true) { await gate.acquire() }
            await gate.release()
        }
        while await !gate.unkeyWaiting { await Task.yield() }
        await mock.setShouldThrowOnRead(true)

        let split = Self.frame([Self.ic7600, 0xE0, 0x0F, 0x01])
        try await radio.sendFrame(try CIVFrame.parse(split))
        await #expect(throws: RigError.timeout) { _ = try await radio.receiveFrame() }
        #expect(await count(split, in: mock) == 1)

        await gate.release()
        await unkey.value
    }

    // MARK: - Per model and link

    /// Hamlib opens the rig with retries off (`rig.c:2151-2152`).
    @Test func connectDoesNotRetry() async throws {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7600())
        await mock.setShouldThrowOnRead(true)
        try await radio.connect()   // the `07 D2` read fails quietly
        #expect(await mock.recordedWrites.count == 1)
    }

    /// The power probe runs with retries off (`icom.c:8640`).
    @Test func powerProbeDoesNotRetry() async throws {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7600())
        await mock.setShouldThrowOnRead(true)
        #expect(try await radio.getPowerState() == false)
        #expect(await mock.recordedWrites.count == 1)
    }

    @Test func retryCountsFollowHamlib() async throws {
        let serial = MockTransport()
        #expect(IcomCIVProtocol.hamlibTransactionRetries(for: .ic7100, transport: serial) == 3)
        #expect(IcomCIVProtocol.hamlibTransactionRetries(for: .ic9700, transport: serial) == 3)
        #expect(IcomCIVProtocol.hamlibTransactionRetries(for: .xieguG90, transport: serial) == 3)
        #expect(IcomCIVProtocol.hamlibTransactionRetries(for: .id5100, transport: serial) == 0)   // id5100.c:375

        // The LAN models declare no `.retry` (ic9700net.c).
        let configuration = try IcomLANConfiguration(
            host: "127.0.0.1", controlPort: 50001, username: "user", password: "secret")
        let lan = try IcomLANTransport(configuration: configuration, for: .Icom.ic9700())
        #expect(IcomCIVProtocol.hamlibTransactionRetries(for: .ic9700, transport: lan) == 0)
    }
}

private actor FrameLog {
    private(set) var frames: [CIVFrame] = []
    func append(_ frame: CIVFrame) { frames.append(frame) }
}
