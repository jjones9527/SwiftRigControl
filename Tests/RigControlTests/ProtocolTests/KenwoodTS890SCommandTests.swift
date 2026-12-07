import Foundation
import Testing
@testable import RigControl

/// TS-890S commands that differ from the other Kenwoods: `AG`, `PR0` and `SM`.
@Suite struct KenwoodTS890SCommandTests {

    private func make(replies: [String: String] = [:]) async throws -> (KenwoodProtocol, MockTransport) {
        let mock = MockTransport()
        let proto = try #require(RadioDefinition.Kenwood.ts890S.createProtocol(transport: mock) as? KenwoodProtocol)
        try await proto.connect()
        await mock.reset()
        for (command, reply) in replies.merging(["ID;": "ID024;"], uniquingKeysWith: { first, _ in first }) {
            await mock.setResponse(for: Data(command.utf8), response: Data(reply.utf8))
        }
        return (proto, mock)
    }

    private func sent(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
    }

    @Test func afGainHasNoReceiverDigit() async throws {
        let (proto, mock) = try await make(replies: ["AG;": "AG100;"])
        try await proto.setAFGain(127)
        #expect(try await proto.getAFGain() == 100)
        #expect(await sent(mock) == ["AG127;", "AG;"])
    }

    @Test func compressorUsesPR0() async throws {
        let (proto, mock) = try await make(replies: ["PR0;": "PR01;"])
        try await proto.setFunction(.compressor, enabled: true)
        try await proto.setFunction(.compressor, enabled: false)
        #expect(try await proto.getFunction(.compressor))
        #expect(await sent(mock) == ["PR01;", "PR00;", "PR0;"])
    }

    @Test(arguments: [
        ("000", 35, 9, 0), ("000", 48, 9, 20), ("000", 11, 6, 0),
        ("001", 11, 3, 0), ("001", 0, 0, 0), ("001", 70, 9, 60)
    ])
    func signalStrengthFollowsTheMeterType(type: String, raw: Int, sUnits: Int, overS9: Int) async throws {
        let (proto, mock) = try await make(replies: [
            "EX00011;": "EX00011 \(type);", "SM;": String(format: "SM%04d;", raw)
        ])
        let strength = try await proto.getSignalStrength()
        #expect(strength.sUnits == sUnits)
        #expect(strength.overS9 == overS9)
        #expect(strength.raw == raw)
        #expect(await sent(mock) == ["EX00011;", "SM;"])
    }
}
