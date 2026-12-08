import Foundation
import Testing
@testable import RigControl

/// RIT/XIT on Kenwood-protocol radios: the three offset write schemes and the
/// reads, which used to send `RC` (clear).
@Suite struct KenwoodClarifierTests {

    private func make(_ radio: RadioDefinition, replies: [String: String] = [:])
        async throws -> (any CATProtocol & SupportsRIT & SupportsXIT, MockTransport)
    {
        let mock = MockTransport()
        let proto = try #require(radio.createProtocol(transport: mock) as? any CATProtocol & SupportsRIT & SupportsXIT)
        try await proto.connect()
        await mock.reset()
        for (command, reply) in replies.merging(["ID;": "ID019;"], uniquingKeysWith: { first, _ in first }) {
            await mock.setResponse(for: Data(command.utf8), response: Data(reply.utf8))
        }
        return (proto, mock)
    }

    private func sent(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
    }

    /// `IF` reply with `field` ending at index 22, RIT on, XIT off.
    private func status(_ field: String) -> String {
        "IF00014074000" + String(repeating: " ", count: 10 - field.count) + field + "10 0002000000 ;"
    }

    @Test(arguments: [RadioDefinition.Kenwood.ts590SG, .Kenwood.ts480SAT, .Kenwood.ts2000, .Flex.flex6000])
    func offsetCommandModelsClearThenWriteFiveDigits(radio: RadioDefinition) async throws {
        let (proto, mock) = try await make(radio)
        try await proto.setRIT(RITXITState(enabled: true, offset: 500))
        try await proto.setXIT(RITXITState(enabled: false, offset: -300))
        try await proto.setRIT(.disabled)
        #expect(await sent(mock) == [
            "RT1;", "RC;", "RU00500;",
            "XT1;", "RC;", "RD00300;", "XT0;",
            "RT1;", "RC;", "RT0;"
        ])
    }

    @Test(arguments: [RadioDefinition.Kenwood.ts890S, .Kenwood.ts990S])
    func relativeModelsMoveByTheDifference(radio: RadioDefinition) async throws {
        // 1 = minus: the radio is at -200 Hz.
        let (proto, mock) = try await make(radio, replies: ["RF;": "RF10200;", "RT;": "RT1;"])
        try await proto.setRIT(RITXITState(enabled: true, offset: 300))
        try await proto.setRIT(RITXITState(enabled: true, offset: -200))
        #expect(await sent(mock) == ["RT1;", "RF;", "RU00500;", "RT1;", "RF;"])
        #expect(try await proto.getRIT() == RITXITState(enabled: true, offset: -200))
    }

    @Test func steppingModelsSendOneCommandPerStep() async throws {
        let (ts570, mock570) = try await make(.Kenwood.ts570D)
        try await ts570.setRIT(RITXITState(enabled: true, offset: 30))
        #expect(await sent(mock570) == ["RT1;", "RC;", "RU;", "RU;", "RU;"])

        let (ts850, mock850) = try await make(.Kenwood.ts850S)
        try await ts850.setXIT(RITXITState(enabled: true, offset: -40))
        #expect(await sent(mock850) == ["XT1;", "RC;", "RD;", "RD;"])
    }

    @Test(arguments: [("+0500", 500), ("-0300", -300), (" 0000", 0), ("-01200", -1200), ("+00040", 40)])
    func readsTheOffsetFromIFWithoutClearingIt(field: String, hertz: Int) async throws {
        let (proto, mock) = try await make(.Kenwood.ts2000, replies: [
            "RT;": "RT1;", "XT;": "XT0;", "IF;": status(field)
        ])
        #expect(try await proto.getRIT() == RITXITState(enabled: true, offset: hertz))
        #expect(try await proto.getXIT() == RITXITState(enabled: false, offset: hertz))
        #expect(await sent(mock) == ["RT;", "IF;", "XT;", "IF;"])
    }

    @Test(arguments: ["IF;", "IF00014074000;", "?;"])
    func aBadStatusReplyThrows(reply: String) async throws {
        let (proto, _) = try await make(.Kenwood.ts590SG, replies: ["RT;": "RT1;", "IF;": reply])
        await #expect(throws: RigError.self) { try await proto.getRIT() }
    }

    @Test func anOffsetOutOfRangeSendsNothing() async throws {
        let (proto, mock) = try await make(.Kenwood.ts590SG)
        await #expect(throws: RigError.self) { try await proto.setRIT(RITXITState(enabled: true, offset: 10_000)) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test(arguments: [RadioDefinition.Flex.powerSDR, .Flex.thetis, .Flex.sdrConsole])
    func sdrClientsWithoutAHamlibClarifierRefuse(radio: RadioDefinition) async throws {
        #expect(!radio.capabilities.supportsRIT)
        #expect(!radio.capabilities.supportsXIT)
        let (proto, mock) = try await make(radio)
        await #expect(throws: RigError.self) { try await proto.setRIT(RITXITState(enabled: true, offset: 100)) }
        await #expect(throws: RigError.self) { try await proto.getXIT() }
        #expect(await mock.recordedWrites.isEmpty)
    }

    // PowerSDR and Thetis keep the RT/XT switches: Hamlib's powersdr_set_func
    // falls through to kenwood_set_func (flex6xxx.c:1174). `rigctl` sends
    // `RT1;` / `XT1;` for `U RIT 1` / `U XIT 1` on both (refused-row probe,
    // Hamlib 8fbfedd). The offset commands stay refused.
    @Test(arguments: [RadioDefinition.Flex.powerSDR, .Flex.thetis])
    func powerSDRSwitchesWithoutOffset(radio: RadioDefinition) async throws {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("RT;".utf8), response: Data("RT1;".utf8))
        await mock.setResponse(for: Data("XT;".utf8), response: Data("XT0;".utf8))
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID019;".utf8))
        let handler = RigctldCommandHandler(rigController: rig)

        #expect(await handler.handle(.setFunc(name: "RIT", enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.setFunc(name: "XIT", enabled: false)).returnCode == .ok)
        #expect(await handler.handle(.getFunc(name: "RIT")).data == ["1"])
        #expect(await handler.handle(.getFunc(name: "XIT")).data == ["0"])
        let writes = await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
        #expect(writes == ["RT1;", "XT0;", "RT;", "XT;"])

        await mock.reset()
        #expect(await handler.handle(.setRIT(hz: 500)).returnCode != .ok)
        #expect(await handler.handle(.getRIT).returnCode != .ok)
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func powerSDRSwitchReadRejectsOtherReplies() async throws {
        let mock = MockTransport()
        let proto = try #require(RadioDefinition.Flex.powerSDR.createProtocol(transport: mock) as? KenwoodProtocol)
        try await proto.connect()
        await mock.reset()
        await mock.setResponse(for: Data("RT;".utf8), response: Data("RT2;".utf8))
        await #expect(throws: RigError.self) { try await proto.clarifierSwitch(xit: false) }
    }

    @Test func sdrConsoleRefusesTheSwitch() async throws {
        let mock = MockTransport()
        let proto = try #require(RadioDefinition.Flex.sdrConsole.createProtocol(transport: mock) as? KenwoodProtocol)
        try await proto.connect()
        await mock.reset()
        await #expect(throws: RigError.self) { try await proto.setClarifierSwitch(xit: false, enabled: true) }
        #expect(await mock.recordedWrites.isEmpty)
    }
}
