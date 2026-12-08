import Foundation
import Testing
@testable import RigControl

/// Mock wire tests for the direct Kenwood and Yaesu level and power-state
/// entry points (project review 2026-12-08, T3), which the rigctld
/// differential does not reach. Frames follow Hamlib `8fbfedd`/`75706af`:
/// TS-590 `ts590.c:585-661` (RG, SQ0, ML, PA) and `kenwood.c:4089-4286`
/// (AG0, MG, PL two values, VG); newcat `newcat.c:4873-4880` (ML1) and its
/// MG / PL / VG `%03d` forms. Mock-tested only.
@Suite struct KenwoodYaesuLevelWireTests {

    struct Row<P: Sendable>: Sendable, CustomTestStringConvertible {
        let name: String
        let query: String?
        let reply: String?
        let sent: [String]
        let expected: String
        let call: @Sendable (P) async throws -> String
        var testDescription: String { name }
    }

    static func set<P>(_ name: String, _ sent: String, _ call: @escaping @Sendable (P) async throws -> Void) -> Row<P> {
        Row(name: name, query: nil, reply: nil, sent: [sent], expected: "()") { try await call($0); return "()" }
    }

    static func get<P, T>(_ name: String, _ query: String, _ reply: String, _ expected: T,
                          _ call: @escaping @Sendable (P) async throws -> T) -> Row<P> {
        Row(name: name, query: query, reply: reply, sent: [query], expected: "\(expected)") { "\(try await call($0))" }
    }

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    private func run<P>(_ radio: RadioDefinition, id: String, _ row: Row<P>) async throws {
        let mock = MockTransport()
        let proto = radio.createProtocol(transport: mock)
        try await proto.connect()
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii(id))
        if let query = row.query, let reply = row.reply {
            await mock.setResponse(for: Self.ascii(query), response: Self.ascii(reply))
        }
        let typed = try #require(proto as? P)
        #expect(try await row.call(typed) == row.expected)
        let writes = await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
        #expect(writes == row.sent)
    }

    // MARK: - Kenwood TS-590SG

    static let ts590SG: [Row<KenwoodProtocol>] = [
        set("AF gain", "AG0128;") { try await $0.setAFGain(128) },
        get("AF gain", "AG0;", "AG0128;", 128) { try await $0.getAFGain() },
        set("RF gain", "RG255;") { try await $0.setRFGain(255) },
        get("RF gain", "RG;", "RG128;", 128) { try await $0.getRFGain() },
        set("squelch", "SQ0040;") { try await $0.setSquelch(40) },
        get("squelch", "SQ0;", "SQ0040;", 40) { try await $0.getSquelch() },
        set("preamp on", "PA1;") { try await $0.setPreamp(1) },
        set("preamp off", "PA0;") { try await $0.setPreamp(0) },
        get("preamp", "PA;", "PA1;", 1) { try await $0.getPreamp() },
        set("mic gain", "MG050;") { try await $0.setMicGain(50) },
        get("mic gain", "MG;", "MG050;", 50) { try await $0.getMicGain() },
        // kenwood.c:4271 sends input and output level together.
        set("compressor", "PL050050;") { try await $0.setCompressorLevel(50) },
        get("compressor", "PL;", "PL050050;", 50) { try await $0.getCompressorLevel() },
        // TS-590SG monitor 0-20 (ts590.c:640): 50% is ML010.
        set("monitor gain", "ML010;") { try await $0.setMonitorGain(50) },
        get("monitor gain", "ML;", "ML010;", 50) { try await $0.getMonitorGain() },
        // VOX gain 0-9 (kenwood.c:4286).
        set("VOX gain", "VG009;") { try await $0.setVOXGain(100) },
        get("VOX gain", "VG;", "VG009;", 100) { try await $0.getVOXGain() },
        get("power state", "PS;", "PS1;", true) { try await $0.getPowerState() },
    ]

    @Test(arguments: ts590SG)
    func ts590SGWire(_ row: Row<KenwoodProtocol>) async throws { try await run(.Kenwood.ts590SG, id: "ID021;", row) }

    @Test func kenwoodPreampOutOfRangeIsRefusedWithoutIO() async throws {
        let mock = MockTransport()
        let proto = try #require(RadioDefinition.Kenwood.ts590SG.createProtocol(transport: mock) as? KenwoodProtocol)
        try await proto.connect()
        await mock.reset()
        await #expect(throws: RigError.self) { try await proto.setPreamp(3) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    // MARK: - Yaesu FTDX-10

    static let ftdx10: [Row<YaesuCATProtocol>] = [
        set("mic gain", "MG050;") { try await $0.setMicGain(50) },
        get("mic gain", "MG;", "MG050;", 50) { try await $0.getMicGain() },
        set("mic gain clamps", "MG100;") { try await $0.setMicGain(150) },
        set("compressor", "PL030;") { try await $0.setCompressorLevel(30) },
        get("compressor", "PL;", "PL030;", 30) { try await $0.getCompressorLevel() },
        // ML1 is the level; ML0 is the monitor switch (newcat.c:4879).
        set("monitor gain", "ML1040;") { try await $0.setMonitorGain(40) },
        get("monitor gain", "ML1;", "ML1040;", 40) { try await $0.getMonitorGain() },
        set("VOX gain", "VG070;") { try await $0.setVOXGain(70) },
        get("VOX gain", "VG;", "VG070;", 70) { try await $0.getVOXGain() },
    ]

    @Test(arguments: ftdx10)
    func ftdx10Wire(_ row: Row<YaesuCATProtocol>) async throws { try await run(.Yaesu.ftdx10, id: "ID0761;", row) }
}
