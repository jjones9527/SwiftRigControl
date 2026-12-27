import Foundation
import Testing
@testable import RigControl

/// The `NL` receiver digit (P1). Hamlib `ba5c3640c` sends `NL1…` for VFO B /
/// Sub only on the FTDX-101D (RIG_TARGETABLE_LEVEL, not excluded at
/// `newcat.c:4919-4923` / `5291-5295`) and on the FTX-1 (`ftx1_vfo_to_p1`,
/// `ftx1.h:110-119`), after resolving RIG_VFO_CURR to the current VFO. The
/// FTDX-101MP, FTDX-10 and FT-710 are excluded by name there; the FT-891 and
/// FT-991(A) do not target levels.
@Suite struct YaesuNoiseBlankerLevelReceiverTests {

    private let parser = RigctldCommandParser()

    private func make(_ radio: RadioDefinition)
        async throws -> (RigController, RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0000;".utf8))
        return (rig, RigctldCommandHandler(rigController: rig), mock)
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try parser.parse(line))
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    /// (radio, `L NB 5` frame with Sub current, `l NB` query with Sub current).
    static let rows: [(String, String, String)] = [
        ("FTDX-101D", "NL1005;", "NL1;"), ("FTX-1", "NL1010;", "NL1;"),
        ("FTDX-101MP", "NL0005;", "NL0;"), ("FTDX-10", "NL0005;", "NL0;"),
        ("FT-710", "NL0005;", "NL0;"), ("FT-991A", "NL0005;", "NL0;"),
    ]

    private static let radios: [String: RadioDefinition] = [
        "FTDX-101D": .Yaesu.ftdx101D, "FTX-1": .Yaesu.ftx1, "FTDX-101MP": .Yaesu.ftdx101MP,
        "FTDX-10": .Yaesu.ftdx10, "FT-710": .Yaesu.ft710, "FT-991A": .Yaesu.ft991A,
    ]

    @Test("L NB / l NB after V Sub use the current receiver where Hamlib does", arguments: rows)
    func bridgeUsesTheCurrentVFO(row: (String, String, String)) async throws {
        let (rig, handler, mock) = try await make(try #require(Self.radios[row.0]))
        // The bridge's current VFO, as a `V Sub` leaves it (selectVFO's own
        // bytes are the TX-VFO `FT` command and not under test here).
        try await rig.selectVFO(.sub)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0000;".utf8))
        let digit = row.2.dropFirst(2).prefix(1)
        await mock.setResponse(for: Data(row.2.utf8), response: Data("NL\(digit)007;".utf8))

        #expect(try await run("L NB 5", handler).returnCode == .ok)
        #expect(try await run("l NB", handler).returnCode == .ok)
        #expect(await writes(mock) == [row.1, "ID;", row.2])
    }

    @Test func mainStaysOnReceiverZero() async throws {
        let (_, handler, mock) = try await make(.Yaesu.ftdx101D)
        #expect(try await run("L NB 5", handler).returnCode == .ok)
        #expect(await writes(mock) == ["NL0005;", "ID;"])
    }

    @Test func libraryAPITargetsSubOnlyWhereHamlibDoes() async throws {
        let (rig, _, mock) = try await make(.Yaesu.ftdx101D)
        let yaesu = try #require(await rig.rawProtocol as? YaesuCATProtocol)
        try await yaesu.setNoiseBlankerLevel(3, vfo: .b)
        await mock.setResponse(for: Data("NL1;".utf8), response: Data("NL1004;".utf8))
        #expect(try await yaesu.noiseBlankerLevel(vfo: .sub) == 4)
        #expect(await writes(mock) == ["NL1003;", "ID;", "NL1;"])

        let (other, _, otherMock) = try await make(.Yaesu.ft891)
        let ft891 = try #require(await other.rawProtocol as? YaesuCATProtocol)
        try await ft891.setNoiseBlankerLevel(3, vfo: .b)
        #expect(await writes(otherMock) == ["NL0003;", "ID;"])
    }

    /// A reply for the other receiver is not this receiver's depth.
    @Test func replyForTheOtherReceiverIsRejected() async throws {
        let (rig, _, mock) = try await make(.Yaesu.ftdx101D)
        let yaesu = try #require(await rig.rawProtocol as? YaesuCATProtocol)
        await mock.setResponse(for: Data("NL1;".utf8), response: Data("NL0004;".utf8))
        await #expect(throws: RigError.self) { _ = try await yaesu.noiseBlankerLevel(vfo: .sub) }
    }
}
