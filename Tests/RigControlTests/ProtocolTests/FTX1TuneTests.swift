import Foundation
import Testing
@testable import RigControl

/// FTX-1 `RIG_OP_TUNE` (Hamlib `ftx1_vfo.c` `ftx1_vfo_op`, `ftx1_ext.c`
/// `ftx1_get_effective_tuner_type`, upstream `bdd8272`): `AC123;` for an
/// ATAS tuner, `AC103;` for everything else, including a failed read.
/// Mock-tested only; no FTX-1 differential or hardware run.
@Suite struct FTX1TuneTests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    /// Replies keyed by query; a missing key times out like a silent radio.
    private func tune(_ replies: [String: String]) async throws -> [String] {
        let mock = MockTransport()
        let proto = try #require(RadioDefinition.Yaesu.ftx1.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await proto.connect()
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID0840;"))
        for (query, reply) in replies {
            await mock.setResponse(for: Self.ascii(query), response: Self.ascii(reply))
        }
        try await proto.performVFOOperation(.tune)
        return await mock.recordedWrites
            .map { String(decoding: $0, as: UTF8.self) }
            .filter { $0.hasPrefix("AC") }
    }

    @Test func tuneIsAdvertised() {
        #expect(RadioCapabilitiesDatabase.Yaesu.ftx1.supportedVFOOperations.contains(.tune))
    }

    @Test func spa1HeadReadsTheActiveAntennaType() async throws {
        let base = ["PC;": "PC2050;"]
        // ANT1 active, ATAS
        #expect(try await tune(base.merging(["EX030704;": "EX0307040;", "EX030701;": "EX0307013;"]) { $1 }) == ["AC123;"])
        // ANT2 active: item 2 decides, ANT1's ATAS is ignored
        #expect(try await tune(base.merging(["EX030704;": "EX0307041;", "EX030702;": "EX0307022;", "EX030701;": "EX0307013;"]) { $1 }) == ["AC103;"])
        // ANT1, INT (SPA-1 internal tuner) still sends the external-port start
        #expect(try await tune(base.merging(["EX030704;": "EX0307040;", "EX030701;": "EX0307010;"]) { $1 }) == ["AC103;"])
    }

    @Test func fieldHeadWithoutSPA1UsesTheGeneralTunerSelect() async throws {
        let base = ["PC;": "PC1006;", "VE4;": "?;"]
        #expect(try await tune(base.merging(["EX030104;": "EX0301041;"]) { $1 }) == ["AC123;"])
        #expect(try await tune(base.merging(["EX030104;": "EX0301040;"]) { $1 }) == ["AC103;"])
    }

    @Test func fieldHeadWithSPA1UsesPerAntennaType() async throws {
        let replies = ["PC;": "PC1006;", "VE4;": "VE4010;", "EX030704;": "EX0307041;", "EX030702;": "EX0307023;"]
        #expect(try await tune(replies) == ["AC123;"])
    }

    @Test func failedReadsFallBackToExternalStart() async throws {
        // Head unreadable, then the antenna query is rejected.
        #expect(try await tune(["PC;": "?;", "EX030704;": "?;"]) == ["AC103;"])
        // Unexpected tuner-select value.
        #expect(try await tune(["PC;": "PC1006;", "VE4;": "?;", "EX030104;": "EX030104x;"]) == ["AC103;"])
    }
}
