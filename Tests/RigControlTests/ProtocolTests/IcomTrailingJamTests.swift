import Foundation
import Testing
@testable import RigControl

/// A CI-V collision jam (`FC FC FC ...`) with no frame after it. Hamlib's
/// `read_icom_frame` ends a frame at `FD` or `FC` (`icom_block_end`,
/// `rigs/icom/frame.c:699` at `ba5c3640c`), so the jam is a collision at once.
/// Through v1.6.0 reads ended at `FD` only and the jam was dropped when the read
/// timed out: `.timeout` after a full reply timeout, and in the echo stage a
/// failure with no resend. Mock-tested only.
@Suite struct IcomTrailingJamTests {

    private static let jam: [UInt8] = [0xFC, 0xFC, 0xFC, 0xFC, 0xFC]
    private static let bcd14074: [UInt8] = [0x00, 0x40, 0x07, 0x14, 0x00]

    private static func read03(to radio: UInt8) -> CIVFrame {
        CIVFrame(to: radio, command: [0x03])
    }

    private func make(_ radio: RadioDefinition, transport: JamCIVTransport) async throws -> IcomCIVProtocol {
        let proto = try #require(radio.createProtocol(transport: transport) as? IcomCIVProtocol)
        try await transport.open()
        await proto.setCollisionRetryDelay(.zero)
        await proto.setExchangeRetryDelay(.zero)
        await proto.setExchangeRetries(0)
        await proto.setResponseTimeout(0.5)
        return proto
    }

    // MARK: Reply stage

    /// IC-9700 over USB (no echo): the jam is `.busy` at once, not `.timeout`.
    /// The old behaviour waited out the whole reply timeout and threw
    /// `.timeout`. The reply takes about 1 ms; a 30 s timeout with a bound of
    /// half that keeps the two apart however loaded the CI runner is (a
    /// 400 ms bound against 500 ms was too close).
    @Test func trailingJamInTheReplyIsBusy() async throws {
        let radio = JamCIVTransport(address: 0xA2) { _, _ in Self.jam }
        let ic9700 = try await make(.Icom.ic9700(), transport: radio)
        await ic9700.setResponseTimeout(30)

        try await ic9700.sendFrame(Self.read03(to: 0xA2))
        let start = ContinuousClock.now
        await #expect(throws: RigError.busy) { _ = try await ic9700.receiveFrame() }
        #expect(ContinuousClock.now - start < .seconds(15))
    }

    /// With the exchange retry on, the resend after the jam is answered well
    /// inside one reply timeout. The old behaviour timed out (30 s here) before
    /// resending, and timing is the only thing that tells the two apart, so
    /// the bound is half the timeout. The exchange takes about 1 ms; a 1 s
    /// bound against a 2 s timeout failed at 1.08 s on a loaded CI runner.
    @Test func trailingJamInTheReplyIsRetriedAtOnce() async throws {
        let radio = JamCIVTransport(address: 0xA2) { index, _ in
            index == 0 ? Self.jam : JamCIVTransport.reply(from: 0xA2, [0x03] + Self.bcd14074)
        }
        let ic9700 = try await make(.Icom.ic9700(), transport: radio)
        await ic9700.setExchangeRetries(3)
        await ic9700.setResponseTimeout(30)

        let start = ContinuousClock.now
        try await ic9700.sendFrame(Self.read03(to: 0xA2))
        #expect(try await ic9700.receiveFrame().data == Self.bcd14074)
        #expect(ContinuousClock.now - start < .seconds(15))
        #expect(await radio.writes.count == 2)
    }

    /// A radio's `FE FE E0 A2 FC FD` answer ends at `FC`; the `FD` left in the
    /// port is not read as the next command's reply.
    @Test func bareTerminatorAfterACollisionIsSkipped() async throws {
        let radio = JamCIVTransport(address: 0xA2) { index, _ in
            index == 0
                ? JamCIVTransport.reply(from: 0xA2, [0xFC])
                : JamCIVTransport.reply(from: 0xA2, [0x03] + Self.bcd14074)
        }
        let ic9700 = try await make(.Icom.ic9700(), transport: radio)

        try await ic9700.sendFrame(Self.read03(to: 0xA2))
        await #expect(throws: RigError.busy) { _ = try await ic9700.receiveFrame() }
        #expect(await radio.pending == [0xFD])

        try await ic9700.sendFrame(Self.read03(to: 0xA2))
        #expect(try await ic9700.receiveFrame().data == Self.bcd14074)
    }

    /// A transport that keeps the default `readUntil(terminator:orAnyOf:timeout:)`
    /// ends reads at `FD` only, as before: the jam is lost and the read times out.
    @Test func transportWithoutAlternatesKeepsTheOldBehaviour() async throws {
        let radio = JamCIVTransport(address: 0xA2, honoursAlternates: false) { _, _ in Self.jam }
        let ic9700 = try await make(.Icom.ic9700(), transport: radio)
        await ic9700.setResponseTimeout(0.1)

        try await ic9700.sendFrame(Self.read03(to: 0xA2))
        await #expect(throws: RigError.timeout) { _ = try await ic9700.receiveFrame() }
    }

    // MARK: Echo stage

    /// IC-7100 on an echoing link: a jam where the echo should be is resent,
    /// where it used to fail as a missing echo.
    @Test func trailingJamInTheEchoStageIsResent() async throws {
        let radio = JamCIVTransport(address: 0x88) { index, frame in
            index == 0 ? Self.jam : frame + JamCIVTransport.reply(from: 0x88, [0x03] + Self.bcd14074)
        }
        let ic7100 = try await make(.Icom.ic7100(), transport: radio)
        await ic7100.noteLinkEchoes(true)

        try await ic7100.sendFrame(Self.read03(to: 0x88))
        let reply = try await ic7100.receiveFrame()
        #expect(reply.command == [0x03])
        #expect(await radio.writes.count == 2)
    }

    /// The rest of a jam is dropped before the resend, so it does not count as
    /// a second collision: one resend for one jam, on the IC-9700, which has no
    /// pre-command flush.
    @Test func restOfTheJamIsFlushedBeforeTheResend() async throws {
        let radio = JamCIVTransport(address: 0xA2) { index, frame in
            index == 0 ? Self.jam : frame + JamCIVTransport.reply(from: 0xA2, [0x03] + Self.bcd14074)
        }
        let ic9700 = try await make(.Icom.ic9700(), transport: radio)
        await ic9700.noteLinkEchoes(true)

        try await ic9700.sendFrame(Self.read03(to: 0xA2))
        let reply = try await ic9700.receiveFrame()
        #expect(reply.command == [0x03])
        #expect(await radio.writes.count == 2)
    }

    // MARK: Framing

    @Test func carryEndsFramesAtTheCollisionByte() {
        var reception = IcomAsyncReception()
        reception.carry = [0xFC, 0xFC, 0xFE, 0xFE, 0x00, 0xA2, 0x00, 0xFD, 0xFE, 0xFE]
        #expect(reception.takeCompleteFrames() == [[0xFC], [0xFC], [0xFE, 0xFE, 0x00, 0xA2, 0x00, 0xFD]])
        #expect(reception.carry == [0xFE, 0xFE])
    }

    @Test func mockSerialTransportAcceptsAnAlternateEnd() async throws {
        let mock = MockSerialTransport()
        try await mock.open()
        await mock.setChunkedResponse([Data([0xFC])])
        let data = try await mock.readUntil(terminator: 0xFD, orAnyOf: [0xFC], timeout: 0.1)
        #expect(data == Data([0xFC]))
    }
}

/// A byte-stream Icom radio scripted per write, whose `readUntil` honours the
/// alternates (or not) and drops a partial frame on timeout, as
/// `IOKitSerialPort` does.
actor JamCIVTransport: SerialTransport {
    let address: UInt8
    let honoursAlternates: Bool
    /// Bytes the radio puts on the wire after write `index` (frame bytes given).
    private let responder: @Sendable (Int, [UInt8]) -> [UInt8]
    private var buffer: [UInt8] = []
    private var opened = false
    private(set) var writes: [[UInt8]] = []

    init(address: UInt8, honoursAlternates: Bool = true,
         responder: @escaping @Sendable (Int, [UInt8]) -> [UInt8]) {
        self.address = address
        self.honoursAlternates = honoursAlternates
        self.responder = responder
    }

    static func reply(from radio: UInt8, _ body: [UInt8]) -> [UInt8] {
        [0xFE, 0xFE, 0xE0, radio] + body + [0xFD]
    }

    var pending: [UInt8] { buffer }

    func open() async throws { opened = true }
    func close() async { opened = false }
    var isOpen: Bool { opened }
    func flush() async throws { buffer.removeAll() }
    func setDTR(_ enabled: Bool) async throws {}
    func setRTS(_ enabled: Bool) async throws {}

    func write(_ data: Data) async throws {
        let frame = [UInt8](data)
        buffer += responder(writes.count, frame)
        writes.append(frame)
    }

    func read(timeout: TimeInterval) async throws -> Data {
        try await waitFor(timeout: timeout) { !$0.isEmpty }
        defer { buffer.removeAll() }
        return Data(buffer)
    }

    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        try await readUntil(terminator: terminator, ends: [terminator], timeout: timeout)
    }

    func readUntil(terminator: UInt8, orAnyOf alternates: Set<UInt8>, timeout: TimeInterval) async throws -> Data {
        let ends = honoursAlternates ? alternates.union([terminator]) : [terminator]
        return try await readUntil(terminator: terminator, ends: ends, timeout: timeout)
    }

    private func readUntil(terminator: UInt8, ends: Set<UInt8>, timeout: TimeInterval) async throws -> Data {
        do {
            try await waitFor(timeout: timeout) { $0.contains { ends.contains($0) } }
        } catch RigError.timeout {
            buffer.removeAll()   // `IOKitSerialPort` drops a partial frame.
            throw RigError.timeout
        }
        let end = buffer.firstIndex { ends.contains($0) }!
        let frame = Array(buffer[...end])
        buffer.removeFirst(end + 1)
        return Data(frame)
    }

    private func waitFor(timeout: TimeInterval, _ ready: ([UInt8]) -> Bool) async throws {
        guard opened else { throw RigError.notConnected }
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(Int(timeout * 1000)))
        while !ready(buffer) {
            guard ContinuousClock.now < deadline else { throw RigError.timeout }
            try await Task.sleep(for: .milliseconds(1))
        }
    }
}
