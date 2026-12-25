import Foundation
import Testing
@testable import RigControl

/// Jupiter (TT-538) VFO B frequency and mode. Hamlib (`ba5c3640c`) marks the
/// TT-538 frequency- and mode-targetable (jupiter.c:165) and names the VFO in
/// `*A`/`*B`, `?A`/`?B` (tt538_set_freq / tt538_get_freq); mode is one
/// `*M<A><B>` pair (tt538_set_mode). Mock-tested only.
@Suite struct TenTecJupiterVFOBTests {

    private func make() async throws -> (TenTecLegacyProtocol, MockSerialTransport) {
        let rig = try RigController(radio: .TenTec.jupiter, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? TenTecLegacyProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        return (proto, mock)
    }

    /// 14.074 MHz = 0x00D6C090, MSB first.
    private static let freqBytes: [UInt8] = [0x00, 0xD6, 0xC0, 0x90]

    // The set is read back from the same VFO (tt538_set_freq, jupiter.c:445-476).

    @Test(arguments: [VFO.b, .sub])
    func setFrequencyOnVFOBWritesStarB(vfo: VFO) async throws {
        let (proto, mock) = try await make()
        await mock.setResponse(for: Data("?B\r".utf8), response: Data([0x42] + Self.freqBytes + [0x0D]))
        try await proto.setFrequency(14_074_000, vfo: vfo)
        #expect(await mock.recordedWrites == [Data([0x2A, 0x42] + Self.freqBytes + [0x0D]), Data("?B\r".utf8)])
    }

    @Test func setFrequencyOnVFOAStillWritesStarA() async throws {
        let (proto, mock) = try await make()
        await mock.setResponse(for: Data("?A\r".utf8), response: Data([0x41] + Self.freqBytes + [0x0D]))
        try await proto.setFrequency(14_074_000, vfo: .a)
        #expect(await mock.recordedWrites == [Data([0x2A, 0x41] + Self.freqBytes + [0x0D]), Data("?A\r".utf8)])
    }

    @Test func getFrequencyOnVFOBQueriesQuestionB() async throws {
        let (proto, mock) = try await make()
        await mock.setResponse(for: Data("?B\r".utf8), response: Data([0x42] + Self.freqBytes + [0x0D]))
        #expect(try await proto.getFrequency(vfo: .b) == 14_074_000)
        #expect(await mock.recordedWrites == [Data("?B\r".utf8)])
    }

    @Test func getFrequencyRejectsAReplyForTheOtherVFO() async throws {
        // tt538_get_freq: respbuf[0] must be the requested VFO letter.
        let (proto, mock) = try await make()
        await mock.setResponse(for: Data("?B\r".utf8), response: Data([0x41] + Self.freqBytes + [0x0D]))
        await #expect(throws: RigError.self) { _ = try await proto.getFrequency(vfo: .b) }
    }

    @Test func setModeOnVFOBKeepsVFOAMode() async throws {
        // `?M` → "M12" (A USB, B LSB); CW on B → "*M13".
        let (proto, mock) = try await make()
        await mock.setResponse(for: Data("?M\r".utf8), response: Data("M12\r".utf8))
        try await proto.setMode(.cw, vfo: .b)
        #expect(await mock.recordedWrites == [Data("?M\r".utf8), Data("*M13\r".utf8)])
    }

    @Test func getModeOnVFOBReadsTheSecondSlot() async throws {
        let (proto, mock) = try await make()
        await mock.setResponse(for: Data("?M\r".utf8), response: Data("M12\r".utf8))
        #expect(try await proto.getMode(vfo: .sub) == .lsb)
        #expect(try await proto.getMode(vfo: .a) == .usb)
    }
}
