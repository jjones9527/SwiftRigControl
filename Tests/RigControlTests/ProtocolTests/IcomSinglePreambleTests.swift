import Foundation
import Testing
@testable import RigControl

/// CI-V frames that arrive with one `FE` preamble byte instead of two.
///
/// Hamlib restores the missing `FE` on a frame addressed to the controller
/// (`E0`) or to broadcast (`00`) before classifying it
/// (`rigs/icom/frame.c:187-197`, `icom_normalize_incoming`), and accepts a
/// shortened echo only when it equals the sent frame minus its first `FE`
/// (`frame.c:338-342`). Both are upstream `1d925e133`, measured at
/// `c615128f2`. Through v1.5.0 every one of these frames threw
/// `invalidResponse` on the serial path; Icom LAN already restored the byte
/// (`IcomLANSession+Receive.swift`).
@Suite struct IcomSinglePreambleTests {

    private static let ic7600: UInt8 = 0x7A
    private static let ic7100: UInt8 = 0x88

    private func connect(
        _ definition: RadioDefinition
    ) async throws -> (MockTransport, IcomCIVProtocol) {
        let mock = MockTransport()
        let proto = try #require(definition.createProtocol(transport: mock) as? IcomCIVProtocol)
        try await mock.open()
        await mock.reset()
        return (mock, proto)
    }

    @Test func aSinglePreambleAckIsAccepted() async throws {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7600())
        await mock.setChunkedResponse([Data([0xFE, 0xE0, Self.ic7600, 0xFB, 0xFD])])
        try await radio.setSplit(true)
    }

    @Test func aSinglePreambleEchoIsSkipped() async throws {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7100())
        await mock.setChunkedResponse([
            Data([0xFE, Self.ic7100, 0xE0, 0x0F, 0x01, 0xFD]),        // our `0F 01`, one FE short
            Data([0xFE, 0xFE, 0xE0, Self.ic7100, 0xFB, 0xFD]),
        ])
        try await radio.setSplit(true)
    }

    @Test func aSinglePreambleBroadcastIsHandedToTheAsyncHandler() async throws {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7100())
        let seen = FrameLog()
        await radio.setAsyncFrameHandler { frame in await seen.append(frame) }
        await mock.setChunkedResponse([
            Data([0xFE, 0x00, Self.ic7100, 0x00, 0x00, 0x00, 0x07, 0x14, 0x00, 0xFD]),  // transceive 14.070 MHz
            Data([0xFE, 0xFE, 0xE0, Self.ic7100, 0xFB, 0xFD]),
        ])
        try await radio.setSplit(true)
        let frames = await seen.frames
        #expect(frames.count == 1)
        #expect(frames.first?.to == 0x00)
        #expect(frames.first?.command == [0x00])
    }

    /// Hamlib takes a shortened frame as the echo only on an exact match with
    /// what was sent, so a different shortened frame still fails the try
    /// (and the exchange is written again, IcomCIVProtocol+Exchange.swift).
    @Test func aShortenedFrameThatIsNotOurEchoStillFails() async throws {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7100())
        await radio.setExchangeRetries(0)
        await mock.setChunkedResponse([
            Data([0xFE, Self.ic7100, 0xE0, 0x0F, 0x00, 0xFD]),        // `0F 00`, but we sent `0F 01`
            Data([0xFE, 0xFE, 0xE0, Self.ic7100, 0xFB, 0xFD]),
        ])
        await #expect(throws: RigError.self) { try await radio.setSplit(true) }
    }

    /// Single-`FE` frames addressed to another station are left alone.
    @Test func aSinglePreambleFrameForAnotherStationStillFails() async throws {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7600())
        await radio.setExchangeRetries(0)
        await mock.setChunkedResponse([Data([0xFE, 0x94, Self.ic7600, 0xFB, 0xFD])])
        await #expect(throws: RigError.self) { try await radio.setSplit(true) }
    }

    @Test func wellFormedFramesAreUnchanged() async throws {
        let (mock, radio) = try await connect(RadioDefinition.Icom.ic7100())
        await mock.setChunkedResponse([
            Data([0xFE, 0xFE, Self.ic7100, 0xE0, 0x0F, 0x01, 0xFD]),
            Data([0xFE, 0xFE, 0xE0, Self.ic7100, 0xFB, 0xFD]),
        ])
        try await radio.setSplit(true)
    }
}

private actor FrameLog {
    var frames: [CIVFrame] = []
    func append(_ frame: CIVFrame) { frames.append(frame) }
}
