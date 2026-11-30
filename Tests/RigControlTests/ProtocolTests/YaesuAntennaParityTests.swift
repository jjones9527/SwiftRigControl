import Foundation
import Testing
@testable import RigControl

@Suite struct YaesuAntennaParityTests {
    @Test(arguments: [RadioDefinition.Yaesu.ft950, .Yaesu.ftdx1200], [1, 2])
    func factoryControllerAndBridge(definition: RadioDefinition, antenna: Int) async throws {
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0244;".utf8))
        await mock.setResponse(for: Data("AN0;".utf8), response: Data("AN0\(antenna)0;".utf8))
        #expect(await rig.capabilities.antennaCount == 2)
        try await rig.selectAntenna(antenna)
        #expect(try await rig.antenna() == antenna)
        let handler = RigctldCommandHandler(rigController: rig)
        let result = await handler.handle(.getAntenna(antenna: 0))
        #expect(result.formatDefault() == "ANT\(antenna)\n0\nANT\(antenna)\nANT\(antenna)\nRPRT 0\n")
        #expect(await mock.recordedWrites == ["AN0\(antenna);", "ID;", "AN0;", "AN0;"].map { Data($0.utf8) })
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0310;".utf8))
        #expect(await handler.handle(.setAntenna(antenna: antenna, option: 0)).returnCode == .ok)
        #expect(await mock.recordedWrites == ["AN0\(antenna);", "ID;"].map { Data($0.utf8) })
        await rig.disconnect()
    }

    @Test(arguments: [RadioDefinition.Yaesu.ft950, .Yaesu.ftdx1200], [0, 3, Int.max])
    func invalidIndexAndOptionDoNotWrite(definition: RadioDefinition, index: Int) async throws {
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await #expect(throws: RigError.self) { try await rig.selectAntenna(index) }
        let result = await RigctldCommandHandler(rigController: rig).handle(.setAntenna(antenna: 1, option: 1))
        #expect(result.returnCode == .notSupported)
        #expect(await mock.recordedWrites.isEmpty)
        await rig.disconnect()
    }

    @Test(arguments: [RadioDefinition.Yaesu.ft950, .Yaesu.ftdx1200],
          ["AN01;", "AN0100;", "AN000;", "AN030;", "AN110;", "AN011;", "AN0x0;"])
    func malformedReadReleasesGate(definition: RadioDefinition, reply: String) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.setResponse(for: Data("AN0;".utf8), response: Data(reply.utf8))
        await #expect(throws: RigError.self) { _ = try await radio.getAntenna() }
        await mock.setResponse(for: Data("AN0;".utf8), response: Data("AN020;".utf8))
        #expect(try await radio.getAntenna() == 2)
    }

    @Test(arguments: [RadioDefinition.Yaesu.ft710, .Yaesu.ftdx10, .Yaesu.ftdx101D])
    func otherModelsRemainUnmapped(definition: RadioDefinition) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.reset()
        await #expect(throws: RigError.self) { try await radio.selectAntenna(1) }
        await #expect(throws: RigError.self) { _ = try await radio.getAntenna() }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test(arguments: [RadioDefinition.Yaesu.ft950, .Yaesu.ftdx1200])
    func rejectionDrainsVerificationAndAllowsNextRead(definition: RadioDefinition) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.reset()
        await mock.setChunkedResponse([Data("N;".utf8), Data("ID0310;".utf8)])
        await #expect(throws: RigError.self) { try await radio.selectAntenna(2) }
        await mock.setResponse(for: Data("AN0;".utf8), response: Data("AN010;".utf8))
        #expect(try await radio.getAntenna() == 1)
        #expect(await mock.recordedWrites == ["AN02;", "ID;", "AN0;"].map { Data($0.utf8) })
    }

    @Test func customCapabilitiesDoNotEnableFamilyInheritance() async throws {
        let mock = MockTransport()
        let radio = YaesuCATProtocol(transport: mock, capabilities: RigCapabilities(antennaCount: 2))
        try await radio.connect()
        await mock.reset()
        await #expect(throws: RigError.self) { try await radio.selectAntenna(1) }
        await #expect(throws: RigError.self) { _ = try await radio.getAntenna() }
        #expect(await mock.recordedWrites.isEmpty)
    }
}
