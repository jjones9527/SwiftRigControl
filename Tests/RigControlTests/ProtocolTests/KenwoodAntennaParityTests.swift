import Foundation
import Testing
@testable import RigControl

@Suite struct KenwoodAntennaParityTests {
    @Test(arguments: [
        (RadioDefinition.Kenwood.ts590S, "AN100;", 1),
        (.Kenwood.ts590SG, "AN210;", 2),
        (.Kenwood.ts890S, "AN2110;", 2),
        (.Kenwood.ts990S, "AN00410;", 4),
        (.Kenwood.ts480SAT, "AN1;", 1),
        (.Kenwood.ts480HX, "AN2;", 2),
    ])
    func existingWireFormsPreserveUnknownBridgeRoutes(fixture: (RadioDefinition, String, Int)) async throws {
        let rig = try RigController(radio: fixture.0, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let query = fixture.0.model == "TS-990S" ? "AN0;" : "AN;"
        await mock.setResponse(for: Data(query.utf8), response: Data(fixture.1.utf8))
        let result = await RigctldCommandHandler(rigController: rig).handle(.getAntenna(antenna: 0))
        #expect(result.formatDefault() == "ANT\(fixture.2)\n0\nANT_UNKNOWN\nANT_UNKNOWN\nRPRT 0\n")
        #expect(await mock.recordedWrites == [Data(query.utf8)])
        await rig.disconnect()
    }

    @Test func unmappedTwoAntennaAdapterDoesNotInheritCommands() async throws {
        let mock = MockTransport()
        let radio = KenwoodProtocol(transport: mock, capabilities: RigCapabilities(antennaCount: 2))
        try await radio.connect()
        await mock.reset()
        await #expect(throws: RigError.self) { try await radio.selectAntenna(1) }
        await #expect(throws: RigError.self) { _ = try await radio.getAntenna() }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test(arguments: [RadioDefinition.Kenwood.ts2000, .Kenwood.ts870S, .Kenwood.ts570D, .Kenwood.ts570S],
          [1, 2])
    func factoryAndBridgeUseShortAN(definition: RadioDefinition, antenna: Int) async throws {
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID019;".utf8))
        await mock.setResponse(for: Data("AN;".utf8), response: Data("AN\(antenna);".utf8))
        #expect(await rig.capabilities.antennaCount == 2)
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setAntenna(antenna: antenna, option: nil)).returnCode == .ok)
        let result = await handler.handle(.getAntenna(antenna: 0))
        #expect(result.formatDefault() == "ANT\(antenna)\n0\nANT_UNKNOWN\nANT_UNKNOWN\nRPRT 0\n")
        #expect(await mock.recordedWrites == ["AN\(antenna);", "ID;", "AN;"].map { Data($0.utf8) })
        await rig.disconnect()
    }

    @Test(arguments: [RadioDefinition.Kenwood.ts2000, .Kenwood.ts870S, .Kenwood.ts570D, .Kenwood.ts570S],
          [0, 3, Int.max])
    func invalidIndexFailsBeforeIO(definition: RadioDefinition, index: Int) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connect()
        await mock.reset()
        await #expect(throws: RigError.self) { try await radio.selectAntenna(index) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test(arguments: [RadioDefinition.Kenwood.ts2000, .Kenwood.ts870S, .Kenwood.ts570D, .Kenwood.ts570S],
          ["AN;", "AN3;", "AN10;", "AN11;", "ANx;"])
    func malformedReplyReleasesGate(definition: RadioDefinition, reply: String) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connect()
        await mock.setResponse(for: Data("AN;".utf8), response: Data(reply.utf8))
        await #expect(throws: RigError.self) { _ = try await radio.getAntenna() }
        await mock.setResponse(for: Data("AN;".utf8), response: Data("AN2;".utf8))
        #expect(try await radio.getAntenna() == 2)
    }

    @Test(arguments: [RadioDefinition.Kenwood.ts2000, .Kenwood.ts870S, .Kenwood.ts570D, .Kenwood.ts570S])
    func zeroReplyHasOnlyTS2000Meaning(definition: RadioDefinition) async throws {
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("AN;".utf8), response: Data("AN0;".utf8))
        if definition.model == "TS-2000" {
            #expect(try await rig.antenna() == 1)
            let result = await RigctldCommandHandler(rigController: rig).handle(.getAntenna(antenna: 0))
            #expect(result.formatDefault() == "ANT1\n0\nANT_UNKNOWN\nANT_UNKNOWN\nRPRT 0\n")
        } else {
            await #expect(throws: RigError.self) { _ = try await rig.antenna() }
        }
        await rig.disconnect()
    }

    @Test(arguments: [RadioDefinition.Kenwood.ts2000, .Kenwood.ts870S, .Kenwood.ts570D, .Kenwood.ts570S])
    func unsupportedBridgeOptionDoesNotWrite(definition: RadioDefinition) async throws {
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let result = await RigctldCommandHandler(rigController: rig).handle(.setAntenna(antenna: 1, option: 1))
        #expect(result.returnCode != .ok)
        #expect(await mock.recordedWrites.isEmpty)
        await rig.disconnect()
    }
}
