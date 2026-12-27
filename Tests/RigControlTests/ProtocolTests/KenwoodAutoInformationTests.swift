import Foundation
import Testing
@testable import RigControl

/// `AI` (auto-information) at connect and disconnect, as Hamlib ba5c3640c's
/// `kenwood_open` / `kenwood_close` (kenwood.c:1519-1806), `flexradio_open`
/// (flex.c:115-158) and `pihpsdr_open` (pihpsdr.c:1352-1373). See
/// `KenwoodAutoInformation.swift`.
@Suite struct KenwoodAutoInformationTests {

    private static func semi(_ s: String) -> Data { Data((s + ";").utf8) }
    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }

    private func connect(_ radio: RadioDefinition, _ script: [String: String], terminator: (String) -> Data = semi)
        async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        for (command, reply) in script { await mock.setResponse(for: terminator(command), response: terminator(reply)) }
        try await rig.connect()
        return (rig, mock)
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    /// Writes made by `disconnect()` alone.
    private func disconnectWrites(_ rig: RigController, _ mock: MockSerialTransport) async -> [String] {
        let before = await mock.recordedWrites.count
        await rig.disconnect()
        return Array(await writes(mock).dropFirst(before))
    }

    // MARK: - Reply parsing

    @Test func hfReplyMustBeThreeCharacters() {
        #expect(KenwoodAutoInformation.state(fromHFReply: "AI0") == false)
        #expect(KenwoodAutoInformation.state(fromHFReply: "AI1") == true)
        #expect(KenwoodAutoInformation.state(fromHFReply: "AI2") == true)
        #expect(KenwoodAutoInformation.state(fromHFReply: "AI 0") == nil)
        #expect(KenwoodAutoInformation.state(fromHFReply: "?") == nil)
        #expect(KenwoodAutoInformation.state(fromSpacedReply: "AI 0") == false)
        #expect(KenwoodAutoInformation.state(fromSpacedReply: "AI 1") == true)
        #expect(KenwoodAutoInformation.state(fromSpacedReply: "AI1") == nil)
    }

    // MARK: - HF: kenwood_open / kenwood_close

    @Test(arguments: [
        (RadioDefinition.Kenwood.ts590SG, "023", "AI1"), (.Kenwood.ts590S, "021", "AI1"),
        (.Kenwood.ts870S, "015", "AI1"), (.Kenwood.ts940S, "001", "AI1"),
        (.Kenwood.ts990S, "022", "AI2"),
    ])
    func autoInformationOnIsTurnedOffAndRestored(radio: RadioDefinition, id: String, restore: String) async throws {
        let (rig, mock) = try await connect(radio, ["ID": "ID\(id)", "AI": "AI1"])
        #expect(await writes(mock) == ["ID;", "AI;", "AI0;", "ID;"])
        // kenwood_close writes the state back (TS-990S: `AI2`, kenwood.c:5925-5927).
        #expect(await disconnectWrites(rig, mock) == ["\(restore);", "ID;"])
    }

    @Test func autoInformationOffIsLeftAndOffIsRestored() async throws {
        let (rig, mock) = try await connect(.Kenwood.ts590SG, ["ID": "ID023", "AI": "AI0"])
        #expect(await writes(mock) == ["ID;", "AI;"])
        // trn_state 0 (off) is >= 0, so kenwood_close sends `AI0`.
        #expect(await disconnectWrites(rig, mock) == ["AI0;", "ID;"])
    }

    @Test(arguments: [
        (RadioDefinition.Kenwood.ts890S, "024"), (.Kenwood.ts480SAT, "020"), (.Kenwood.ts480HX, "020"),
        (.Kenwood.ts570D, "017"), (.Kenwood.ts570S, "018"), (.Kenwood.ts2000, "019"),
    ])
    func backendsWithoutARestoreOnlyTurnItOff(radio: RadioDefinition, id: String) async throws {
        // No `.rig_close` (TS-890S, TS-480, TS-570), or `has_ps` 0 (TS-2000).
        let (rig, mock) = try await connect(radio, ["ID": "ID\(id)", "AI": "AI1"])
        #expect(await writes(mock) == ["ID;", "AI;", "AI0;", "ID;"])
        #expect(await disconnectWrites(rig, mock).isEmpty)
    }

    @Test(arguments: [
        (RadioDefinition.Kenwood.ts850S, "009"), (.Kenwood.ts450S, "010"), (.Kenwood.ts690S, "011"),
        (.Kenwood.ts950S, "008"), (.Kenwood.ts950SDX, "012"),
    ])
    func modelsWithoutAnAIReadSendAI0(radio: RadioDefinition, id: String) async throws {
        // kenwood_get_trn refuses them (kenwood.c:5958-5963): state unknown,
        // so `AI0` is sent and nothing is restored.
        let (rig, mock) = try await connect(radio, ["ID": "ID\(id)"])
        #expect(await writes(mock) == ["ID;", "AI0;", "ID;"])
        #expect(await disconnectWrites(rig, mock).isEmpty)
    }

    @Test func anUnreadableStateIsTurnedOffButNotRestored() async throws {
        let (rig, mock) = try await connect(.Kenwood.ts590SG, ["ID": "ID023", "AI": "?"])
        #expect(await writes(mock) == ["ID;", "AI;", "AI0;", "ID;"])
        #expect(await disconnectWrites(rig, mock).isEmpty)
    }

    @Test func anotherModelsIDSkipsTheReadAndRestore() async throws {
        // A TS-590S answering the TS-590SG definition: Hamlib leaves `AI`
        // alone; we still send `AI0`, as every connect did before.
        let (rig, mock) = try await connect(.Kenwood.ts590SG, ["ID": "ID021", "AI": "AI1"])
        #expect(await writes(mock) == ["ID;", "AI0;", "ID;"])
        #expect(await disconnectWrites(rig, mock).isEmpty)
        let kenwood = try #require(await rig.rawProtocol as? KenwoodProtocol)
        #expect(await kenwood.identityAtConnect == .identified("021"))
    }

    @Test func noIDAnswerSendsNothingMore() async throws {
        let (rig, mock) = try await connect(.Kenwood.ts590SG, [:])
        #expect(await rig.isConnected)
        #expect(await writes(mock) == ["ID;"])
        let kenwood = try #require(await rig.rawProtocol as? KenwoodProtocol)
        #expect(await kenwood.identityAtConnect == .noAnswer)
    }

    // MARK: - Emulations

    @Test func flex6000ReadsThenAlwaysSendsAI0() async throws {
        // flexradio_open: any ID, `AI` read, `AI0` whatever it read; no restore.
        let (rig, mock) = try await connect(.Flex.flex6000, ["ID": "ID904", "AI": "AI0"])
        #expect(await writes(mock) == ["ID;", "AI;", "AI0;", "ID;"])
        #expect(await disconnectWrites(rig, mock).isEmpty)
    }

    @Test(arguments: [RadioDefinition.Flex.powerSDR, .Flex.thetis])
    func powerSDRAndThetisGetNoAICommand(radio: RadioDefinition) async throws {
        let (rig, mock) = try await connect(radio, ["ID": "ID900"])
        #expect(await writes(mock) == ["ID;"])
        #expect(await disconnectWrites(rig, mock).isEmpty)
    }

    @Test func piHPSDRSendsAI0WithoutARead() async throws {
        let (_, mock) = try await connect(.Flex.pihpsdr, ["ID": "ID019"])
        #expect(await writes(mock) == ["ID;", "AI0;", "ID;"])
    }

    @Test(arguments: [RadioDefinition.Lab599.tx500, .Flex.sdrConsole, .QRPLabs.qcxQDX])
    func unlistedModelsStillTurnItOff(radio: RadioDefinition) async throws {
        // Hamlib's `ID` table never names these drivers; we keep `AI0`.
        let (rig, mock) = try await connect(radio, ["ID": "ID019"])
        #expect(await writes(mock) == ["ID;", "AI0;", "ID;"])
        #expect(await disconnectWrites(rig, mock).isEmpty)
    }

    // MARK: - Handhelds

    @Test(arguments: [(RadioDefinition.Kenwood.thd74, "TH-D74"), (.Kenwood.thd75, "TH-D75")])
    func thd74FamilyTurnsAIOffWithTheSpacedForm(radio: RadioDefinition, id: String) async throws {
        let (rig, mock) = try await connect(radio, ["ID": "ID \(id)", "AI": "AI 1", "AI 0": "AI 0", "BC": "BC 0"],
                                            terminator: Self.cr)
        #expect(await writes(mock) == ["ID\r", "AI\r", "AI 0\r", "BC\r"])
        // thd74.c has no `.rig_close`.
        #expect(await disconnectWrites(rig, mock).isEmpty)
    }

    @Test func thd74TakesAnotherModelsIDWithoutTheAIExchange() async throws {
        let (_, mock) = try await connect(.Kenwood.thd74, ["ID": "ID TH-D75", "AI": "AI 1", "BC": "BC 0"],
                                          terminator: Self.cr)
        #expect(await writes(mock) == ["ID\r", "BC\r"])
    }

    @Test func tmV71SendsHamlibsHFFormAndRestoresNothing() async throws {
        // kenwood_get_trn's HF branch wants 3 characters; `AI 0` fails it, so
        // the state is unknown, `AI0` is sent and kenwood_close restores nothing.
        let (rig, mock) = try await connect(
            .Kenwood.tmV71, ["ID": "ID TM-V71", "AI": "AI 0", "AI0": "?", "BC": "BC 0,0", "VM 0": "VM 0,0"],
            terminator: Self.cr)
        #expect(await writes(mock) == ["ID\r", "AI\r", "AI0\r", "ID\r", "BC\r", "VM 0\r"])
        #expect(await disconnectWrites(rig, mock).isEmpty)
    }

    @Test func thfRestoresAStateItCouldRead() async throws {
        // A 3-character reply passes kenwood_get_trn, so kenwood_close writes
        // it back (`AI1`, verified with `ID`).
        let (rig, mock) = try await connect(
            .Kenwood.thF6A, ["ID": "ID TH-F6", "AI": "AI1", "BC": "BC 0", "VMC 0": "VMC 0,0"],
            terminator: Self.cr)
        #expect(await writes(mock) == ["ID\r", "AI\r", "AI0\r", "ID\r", "BC\r", "VMC 0\r"])
        #expect(await disconnectWrites(rig, mock) == ["AI1\r", "ID\r"])
    }

    @Test(arguments: [RadioDefinition.Kenwood.thd72A, .Kenwood.tmD710])
    func backendsWithTheirOwnOpenSendNoAI(radio: RadioDefinition) async throws {
        let (_, mock) = try await connect(radio, ["AI": "AI 1", "BC": "BC 0", "BC 0": "BC 0", "VM 0": "VM 0,0"],
                                          terminator: Self.cr)
        #expect(!(await writes(mock)).contains { $0.hasPrefix("AI") })
    }
}
