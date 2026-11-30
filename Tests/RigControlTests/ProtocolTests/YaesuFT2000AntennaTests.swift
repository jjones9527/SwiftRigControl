import Foundation
import Testing
@testable import RigControl

@Suite struct YaesuFT2000AntennaTests {
    @Test(arguments: [1, 2], [0, 1])
    func bridgeSeparatesReceiveOnlyInput(tx: Int, rxOnly: Int) async throws {
        let rig = try RigController(radio: .Yaesu.ft2000, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("AN0;".utf8), response: Data("AN0\(tx)\(rxOnly);".utf8))
        #expect(await rig.capabilities.antennaCount == 2)
        #expect(try await rig.antenna() == tx)
        let result = await RigctldCommandHandler(rigController: rig).handle(.getAntenna(antenna: 0))
        let rx = rxOnly == 1 ? 5 : tx
        #expect(result.formatDefault() == "ANT\(tx)\n0\nANT\(tx)\nANT\(rx)\nRPRT 0\n")
        #expect(await mock.recordedWrites == ["AN0;", "AN0;"].map { Data($0.utf8) })
        await rig.disconnect()
    }

    @Test(arguments: [1, 2])
    func factorySetterUsesVerifiedAN(tx: Int) async throws {
        let rig = try RigController(radio: .Yaesu.ft2000, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0251;".utf8))
        let result = await RigctldCommandHandler(rigController: rig).handle(.setAntenna(antenna: tx, option: 0))
        #expect(result.returnCode == .ok)
        #expect(await mock.recordedWrites == ["AN0\(tx);", "ID;"].map { Data($0.utf8) })
        await rig.disconnect()
    }

    @Test(arguments: [0, 3, 4, 5, Int.max])
    func sparseReceiveChoiceAndOptionsAreNotTransmitAntennas(index: Int) async throws {
        let rig = try RigController(radio: .Yaesu.ft2000, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await #expect(throws: RigError.self) { try await rig.selectAntenna(index) }
        let result = await RigctldCommandHandler(rigController: rig).handle(.setAntenna(antenna: 1, option: 1))
        #expect(result.returnCode == .notSupported)
        #expect(await mock.recordedWrites.isEmpty)
        await rig.disconnect()
    }

    @Test(arguments: ["AN01;", "AN0110;", "AN000;", "AN030;", "AN050;", "AN111;", "AN012;"])
    func malformedRepliesReleaseOwnership(reply: String) async throws {
        let (mock, radio) = try await makeRadio()
        await mock.setResponse(for: Data("AN0;".utf8), response: Data(reply.utf8))
        await #expect(throws: RigError.self) { _ = try await radio.ft2000AntennaRouting() }
        await mock.setResponse(for: Data("AN0;".utf8), response: Data("AN021;".utf8))
        let route = try await radio.ft2000AntennaRouting()
        #expect(route.current == 2 && route.tx == 2 && route.rx == 5)
    }

    @Test func rejectedSetterAndReadTimeoutAllowRecovery() async throws {
        let (mock, radio) = try await makeRadio()
        await mock.setChunkedResponse([Data("N;".utf8), Data("ID0251;".utf8)])
        await #expect(throws: RigError.self) { try await radio.selectAntenna(2) }
        await mock.setShouldThrowOnRead(true)
        await #expect(throws: RigError.self) { _ = try await radio.getAntenna() }
        await mock.setShouldThrowOnRead(false)
        await mock.setResponse(for: Data("AN0;".utf8), response: Data("AN011;".utf8))
        #expect(try await radio.getAntenna() == 1)
    }

    @Test func incorrectCapabilityDoesNotEnableProfile() async throws {
        let mock = MockTransport()
        let radio = YaesuCATProtocol(transport: mock, capabilities: RigCapabilities(antennaCount: 5), receiverSettingsModel: .ft2000)
        try await radio.connect()
        await mock.reset()
        await #expect(throws: RigError.self) { try await radio.selectAntenna(5) }
        await #expect(throws: RigError.self) { _ = try await radio.getAntenna() }
        #expect(await mock.recordedWrites.isEmpty)
    }

    private func makeRadio() async throws -> (MockTransport, YaesuCATProtocol) {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ft2000.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.reset()
        return (mock, radio)
    }
}
