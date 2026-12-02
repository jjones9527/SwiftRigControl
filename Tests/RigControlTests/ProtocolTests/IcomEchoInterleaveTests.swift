import Foundation
import Testing
@testable import RigControl

/// Hamlib `4a9adfd` ("pass the received length for frames read before the
/// echo"): on an echoing CI-V port a radio frame can arrive between the echo
/// and the reply. Hamlib handed it to its async handler with the length of
/// the command it sent, truncating scope data, wrapping a length below zero,
/// and letting a lone `FC` collision byte pass for a 0 Hz frequency.
///
/// SwiftRigControl parses every frame from its own bytes, so the bug class
/// doesn't apply. These tests pin that behaviour.
@Suite struct IcomEchoInterleaveTests {

    private static let radio: UInt8 = 0x88   // IC-7100 default CI-V address
    private static let bcd14074: [UInt8] = [0x00, 0x40, 0x07, 0x14, 0x00]

    private func connectIC7100() async throws -> (MockTransport, IcomCIVProtocol) {
        let mock = MockTransport()
        let proto = try #require(RadioDefinition.Icom.ic7100().createProtocol(transport: mock) as? IcomCIVProtocol)
        try await mock.open()
        await mock.reset()
        return (mock, proto)
    }

    private static func frame(to: UInt8, from: UInt8, _ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, to, from] + body + [0xFD])
    }

    /// `07 00` (select VFO A) echo and ACK, sent before a VFO A read.
    private static let selectVFOA: [Data] = [
        frame(to: radio, from: 0xE0, [0x07, 0x00]), frame(to: 0xE0, from: radio, [0xFB]),
    ]

    @Test func frameBetweenEchoAndReplyIsHandledWholeAndReplyReturned() async throws {
        let (mock, ic7100) = try await connectIC7100()
        let seen = FrameLog()
        await ic7100.setAsyncFrameHandler { frame in await seen.append(frame) }

        // VFO A selection (echo + ACK), echo of `03`, a transceive frequency
        // broadcast (to 00) in between, then the reply.
        let broadcast: [UInt8] = [0x00, 0x00, 0x50, 0x07, 0x07, 0x00]   // 7.075 MHz
        let replies: [Data] = Self.selectVFOA + [
            Self.frame(to: Self.radio, from: 0xE0, [0x03]),
            Self.frame(to: 0x00, from: Self.radio, broadcast),
            Self.frame(to: 0xE0, from: Self.radio, [0x03] + Self.bcd14074),
        ]
        await mock.setChunkedResponse(replies)

        #expect(try await ic7100.getFrequency(vfo: .a) == 14_074_000)
        let frames = await seen.frames
        #expect(frames.count == 1)
        #expect(frames.first?.data == Array(broadcast.dropFirst()))
    }

    @Test func shortTransceiveFrequencyFrameNeverBecomesZeroHz() async throws {
        // A truncated 00 broadcast (as a collision could leave) must not
        // decode as 0 Hz: BCD frequency requires exactly five bytes.
        let (_, ic7100) = try await connectIC7100()
        let frame = try CIVFrame.parse(Self.frame(to: 0x00, from: Self.radio, [0x00]))
        await #expect(throws: RigError.invalidResponse) { _ = try await ic7100.asyncState(for: frame) }
    }

    @Test func leadingCollisionByteFailsClosed() async throws {
        let (mock, ic7100) = try await connectIC7100()
        // FC (collision) prefixed to the reply: not a CI-V frame, so the
        // read fails rather than reporting a frequency. Hamlib retries the
        // command on collision (frame.c:343-367); see the transport backlog.
        var collided = Data([0xFC])
        collided.append(Self.frame(to: 0xE0, from: Self.radio, [0x03] + Self.bcd14074))
        let replies: [Data] = Self.selectVFOA + [Self.frame(to: Self.radio, from: 0xE0, [0x03]), collided]
        await mock.setChunkedResponse(replies)
        await #expect(throws: RigError.invalidResponse) { _ = try await ic7100.getFrequency(vfo: .a) }
    }
}

private actor FrameLog {
    var frames: [CIVFrame] = []
    func append(_ frame: CIVFrame) { frames.append(frame) }
}
