import Foundation
import Testing
@testable import RigControl

@Suite struct SplitSetterParityTests {
    private func ts990() async throws -> (KenwoodProtocol, MockTransport) {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Kenwood.ts990S.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID022;".utf8))
        return (radio, mock)
    }

    @Test(arguments: [false, true])
    func ts990UsesDocumentedMainSubSplit(enabled: Bool) async throws {
        let (radio, mock) = try await ts990()
        try await radio.setSplit(enabled)
        let expected = enabled ? ["CB0;", "ID;", "TB1;", "ID;"] : ["TB0;", "ID;"]
        #expect(await mock.recordedWrites == expected.map { Data($0.utf8) })
    }

    @Test(arguments: [
        RadioDefinition.Kenwood.ts990S, .Elecraft.k3, .Yaesu.ft991A, .Icom.ic7300(),
    ], ["VFOA", "Main", "unknown", "MEM"])
    func unimplementedOrUnknownTXTargetsDoNotChangeRadio(definition: RadioDefinition, target: String) async throws {
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        let command = try RigctldCommandParser().parse("S 1 \(target)")
        let response = await handler.handle(command)
        #expect(response.returnCode != .ok)
        #expect(await mock.recordedWrites.isEmpty)
        await rig.disconnect()
    }

    @Test(arguments: ["S 1 VFOB", "\\set_split_vfo 1 Sub", "S VFOA 1 VFOB"])
    func ts990BridgePreservesImplementedTXTarget(line: String) async throws {
        let rig = try RigController(radio: .Kenwood.ts990S, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID022;".utf8))
        let command = try RigctldCommandParser().parse(line)
        let response = await RigctldCommandHandler(rigController: rig).handle(command)
        #expect(response.formatDefault() == "RPRT 0\n")
        #expect(await mock.recordedWrites == ["CB0;", "ID;", "TB1;", "ID;"].map { Data($0.utf8) })
        await rig.disconnect()
    }

    @Test(arguments: ["VFOA", "VFOB", "Main", "Sub"])
    func disablingSplitJoinsRXAndTXWithoutChangingReceiver(target: String) async throws {
        let rig = try RigController(radio: .Kenwood.ts990S, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID022;".utf8))
        let command = try RigctldCommandParser().parse("\\set_split_vfo 0 \(target)")
        let response = await RigctldCommandHandler(rigController: rig).handle(command)
        #expect(response.formatDefault() == "RPRT 0\n")
        #expect(await mock.recordedWrites == [Data("TB0;".utf8), Data("ID;".utf8)])
        await rig.disconnect()
    }

    @Test(arguments: ["S 1 VFOB junk", "S VFOA 1 VFOB junk",
                      "\\set_split_vfo 1 Sub junk", "\\set_split_vfo VFOA 1 VFOB junk"])
    func splitParserRejectsUnusedTrailingArguments(line: String) {
        #expect(throws: RigctldCommandParser.ParseError.self) { _ = try RigctldCommandParser().parse(line) }
    }

    @Test(arguments: ["S VFOB 1 VFOB", "S Sub 1 VFOA", "S currVFO 1 VFOB",
                      "\\set_split_vfo VFOB 1 VFOA", "\\set_split_vfo MEM 0 VFOB"])
    func unsupportedReceivePrefixesAreNotSilentlyDiscarded(line: String) {
        #expect(throws: RigctldCommandParser.ParseError.self) { _ = try RigctldCommandParser().parse(line) }
    }
}
