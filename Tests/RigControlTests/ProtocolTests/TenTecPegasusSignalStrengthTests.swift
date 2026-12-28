import Foundation
import Testing
@testable import RigControl

/// Pegasus (TT-550) signal strength: Hamlib `ba5c3640c` `tt550_get_level`
/// `RIG_LEVEL_STRENGTH` (`tt550.c:1209-1234`) writes `?S\r`, reads six bytes
/// and reports `(reply[2] - '0') * 6 - 54` dB relative to S9.
@Suite struct TenTecPegasusSignalStrengthTests {

    private static let query = Data("?S\r".utf8)

    private func makePegasus(reply: [UInt8]) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: .TenTec.pegasus, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? TenTecLegacyProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Self.query, response: Data(reply))
        return (rig, mock)
    }

    /// `S`, two ASCII S-number digits, two fraction bytes, CR.
    @Test("Scaled from the second ASCII digit, as Hamlib", arguments: [
        (UInt8(ascii: "0"), -54), (UInt8(ascii: "5"), -24), (UInt8(ascii: "9"), 0),
    ])
    func sendsQuestionSAndScalesLikeHamlib(digit: UInt8, dB: Int) async throws {
        let (rig, mock) = try await makePegasus(reply: [0x53, 0x30, digit, 0x12, 0x34, 0x0D])
        let strength = try await rig.signalStrength()
        #expect(strength.calibratedDBRelativeToS9 == dB)
        #expect(await mock.recordedWrites == [Self.query])
    }

    @Test func bridgeLevelStrengthMatchesHamlib() async throws {
        let (rig, _) = try await makePegasus(reply: [0x53, 0x30, 0x37, 0x00, 0x80, 0x0D])
        let handler = RigctldCommandHandler(rigController: rig)
        let response = await handler.handle(try RigctldCommandParser().parse("l STRENGTH"))
        #expect(response.formatDefault().split(separator: "\n").map(String.init) == ["-12"])
    }

    /// `l RAWSTR` writes `?X\r` and prints `(reply[1] << 8) + reply[2]`
    /// from the five-byte reply, with C `char` sign extension as on the
    /// macOS Hamlib build (`tt550.c:1236-1255`).
    @Test(arguments: [
        ([UInt8(ascii: "X"), 0x00, 0x7F, 0x00, 0x0D], "127"),
        ([UInt8(ascii: "X"), 0x01, 0x10, 0x00, 0x0D], "272"),
        ([UInt8(ascii: "X"), 0x00, 0x90, 0x00, 0x0D], "-112"),
    ])
    func bridgeLevelRawStrengthReadsQuestionX(reply: [UInt8], expected: String) async throws {
        let (rig, mock) = try await makePegasus(reply: [])
        await mock.setResponse(for: Data("?X\r".utf8), response: Data(reply))
        let handler = RigctldCommandHandler(rigController: rig)
        let response = await handler.handle(try RigctldCommandParser().parse("l RAWSTR"))
        #expect(response.formatDefault().split(separator: "\n").map(String.init) == [expected])
        #expect(await mock.recordedWrites == [Data("?X\r".utf8)])
    }

    /// The RX-320 keeps Hamlib `tentec_get_level`'s `X` query.
    @Test func rx320StillSendsX() async throws {
        let rig = try RigController(radio: .TenTec.rx320, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? TenTecLegacyProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("X\r".utf8), response: Data([84, 0x0D]))
        _ = try await rig.signalStrength()
        #expect(await mock.recordedWrites == [Data("X\r".utf8)])
    }
}
