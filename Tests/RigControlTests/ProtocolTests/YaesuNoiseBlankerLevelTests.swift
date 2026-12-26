import Foundation
import Testing
@testable import RigControl

/// `L NB` / `l NB` on the Yaesus whose Hamlib caps declare RIG_LEVEL_NB
/// (`NL`, Hamlib `ba5c3640c` `newcat.c:4900-4925`, `ftx1_noise.c:139-184`).
/// The `L NB 5` frames are the ones `rigctl` wrote in the 2026-12-26
/// refused-rows run (`Scripts/hamlib-refused-rows.py`).
@Suite struct YaesuNoiseBlankerLevelTests {

    private let parser = RigctldCommandParser()

    static let newcat: [(String, RadioDefinition)] = [
        ("FT-710", .Yaesu.ft710), ("FT-891", .Yaesu.ft891), ("FT-991", .Yaesu.ft991),
        ("FT-991A", .Yaesu.ft991A), ("FTDX-10", .Yaesu.ftdx10), ("FTDX-101D", .Yaesu.ftdx101D),
        ("FTDX-101MP", .Yaesu.ftdx101MP),
    ]

    private func make(_ radio: RadioDefinition)
        async throws -> (RigController, RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        // newcat verifies each set with `ID;` (newcat_set_cmd); the harness drops it.
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0000;".utf8))
        return (rig, RigctldCommandHandler(rigController: rig), mock)
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try parser.parse(line))
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    @Test("newcat: L NB 5 is NL0005; (unscaled, newcat.c:4900)", arguments: newcat.map(\.0))
    func newcatWritesUnscaledLevel(name: String) async throws {
        let radio = try #require(Self.newcat.first { $0.0 == name }?.1)
        let (_, handler, mock) = try await make(radio)
        #expect(try await run("L NB 5", handler).returnCode == .ok)
        #expect(await writes(mock) == ["NL0005;", "ID;"])
    }

    @Test func newcatTruncatesAFractionLikeHamlibsIntConversion() async throws {
        let (_, handler, mock) = try await make(.Yaesu.ft991A)
        #expect(try await run("L NB 0.5", handler).returnCode == .ok)
        #expect(try await run("L NB 10", handler).returnCode == .ok)
        #expect(await writes(mock) == ["NL0000;", "ID;", "NL0010;", "ID;"])
    }

    @Test func ftx1ScalesTheValueByTenAndClamps() async throws {
        let (_, handler, mock) = try await make(.Yaesu.ftx1)
        #expect(try await run("L NB 5", handler).returnCode == .ok)
        #expect(try await run("L NB 0.5", handler).returnCode == .ok)
        #expect(await writes(mock) == ["NL0010;", "ID;", "NL0005;", "ID;"])
    }

    @Test(arguments: ["-1", "10.5", "x"])
    func outOfRangeIsRejectedBeforeIO(value: String) async throws {
        let (_, handler, mock) = try await make(.Yaesu.ft710)
        #expect(try await run("L NB \(value)", handler).returnCode != .ok)
        #expect(await writes(mock).isEmpty)
    }

    @Test func newcatReadReturnsTheDigits() async throws {
        let (_, handler, mock) = try await make(.Yaesu.ftdx10)
        await mock.setResponse(for: Data("NL0;".utf8), response: Data("NL0007;".utf8))
        #expect(try await run("l NB", handler).formatDefault() == "7.000000\n")
        #expect(await writes(mock) == ["NL0;"])
    }

    @Test func ftx1ReadDividesByTen() async throws {
        let (_, handler, mock) = try await make(.Yaesu.ftx1)
        await mock.setResponse(for: Data("NL0;".utf8), response: Data("NL0005;".utf8))
        #expect(try await run("l NB", handler).formatDefault() == "0.500000\n")
    }

    @Test func libraryAPIBoundsAndUnsupportedModels() async throws {
        let (rig, _, mock) = try await make(.Yaesu.ft891)
        let yaesu = try #require(await rig.rawProtocol as? YaesuCATProtocol)
        try await yaesu.setNoiseBlankerLevel(3)
        await #expect(throws: RigError.self) { try await yaesu.setNoiseBlankerLevel(11) }
        #expect(await writes(mock) == ["NL0003;", "ID;"])

        let (other, _, otherMock) = try await make(.Yaesu.ftdx3000)
        let ftdx3000 = try #require(await other.rawProtocol as? YaesuCATProtocol)
        #expect(await ftdx3000.supportsNoiseBlankerLevel == false)
        await #expect(throws: RigError.self) { try await ftdx3000.setNoiseBlankerLevel(3) }
        #expect(await writes(otherMock).isEmpty)
    }
}
