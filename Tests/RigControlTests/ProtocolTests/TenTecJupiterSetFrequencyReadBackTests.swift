import Foundation
import Testing
@testable import RigControl

/// Jupiter (TT-538) set-frequency read-back, as Hamlib `tt538_set_freq`
/// (jupiter.c:445-476 at ba5c3640c): write `*A`, read `?A`, and repeat up to
/// `.retry` = 3 more times (jupiter.c:148) while the radio reads back a
/// different frequency. Mock-tested only.
@Suite struct TenTecJupiterSetFrequencyReadBackTests {

    private func make() async throws -> (TenTecLegacyProtocol, MockSerialTransport) {
        let rig = try RigController(radio: .TenTec.jupiter, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? TenTecLegacyProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        return (proto, mock)
    }

    /// 14.074 MHz and 14.000 MHz, MSB first.
    private static let wanted: [UInt8] = [0x00, 0xD6, 0xC0, 0x90]
    private static let other: [UInt8] = [0x00, 0xD5, 0x9F, 0x80]

    private static let set = Data([0x2A, 0x41] + wanted + [0x0D])
    private static let query = Data("?A\r".utf8)
    private static func reply(_ freq: [UInt8]) -> Data { Data([0x41] + freq + [0x0D]) }

    @Test func matchOnTheFirstReadBackStops() async throws {
        let (proto, mock) = try await make()
        await mock.setResponse(for: Self.query, response: Self.reply(Self.wanted))
        try await proto.setFrequency(14_074_000, vfo: .a)
        #expect(await mock.recordedWrites == [Self.set, Self.query])
    }

    @Test func aMismatchWritesAgainUntilTheRadioAgrees() async throws {
        let (proto, mock) = try await make()
        await mock.setChunkedResponse([Self.reply(Self.other), Self.reply(Self.wanted)])
        try await proto.setFrequency(14_074_000, vfo: .a)
        #expect(await mock.recordedWrites == [Self.set, Self.query, Self.set, Self.query])
    }

    @Test func aPersistentMismatchStopsAfterFourTriesWithoutAnError() async throws {
        // `while (freq != freqchk && --retry >= 0)` with retry 3: four writes,
        // then tt538_set_freq returns the read-back's RIG_OK.
        let (proto, mock) = try await make()
        await mock.setResponse(for: Self.query, response: Self.reply(Self.other))
        try await proto.setFrequency(14_074_000, vfo: .a)
        #expect(await mock.recordedWrites == Array(repeating: [Self.set, Self.query], count: 4).flatMap { $0 })
        // The radio's own frequency is what a later read reports.
        #expect(try await proto.getFrequency(vfo: .a) == 14_000_000)
    }

    @Test func aFailedReadBackIsThrownWithoutRetrying() async throws {
        let (proto, mock) = try await make()
        await mock.setResponse(for: Self.query, response: Data([0x42] + Self.wanted + [0x0D]))
        await #expect(throws: RigError.invalidResponse) { try await proto.setFrequency(14_074_000, vfo: .a) }
        #expect(await mock.recordedWrites == [Self.set, Self.query])
    }

    @Test func aWriteThatKeepsFailingIsThrownAfterTheRetries() async throws {
        let (proto, mock) = try await make()
        await mock.setShouldThrowOnWrite(true)
        await #expect(throws: RigError.self) { try await proto.setFrequency(14_074_000, vfo: .a) }
        #expect(await mock.recordedWrites.isEmpty)
    }
}
