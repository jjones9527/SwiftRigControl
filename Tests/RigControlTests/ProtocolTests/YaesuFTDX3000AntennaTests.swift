import Foundation
import Testing
@testable import RigControl

@Suite struct YaesuFTDX3000AntennaTests {
    @Test(arguments: [1, 2, 3])
    func selectionUsesANAndVerification(index: Int) async throws {
        let rig = try RigController(radio: .Yaesu.ftdx3000, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0462;".utf8))
        await mock.setResponse(for: Data("AN0;".utf8), response: Data("AN0\(index)0;".utf8))
        #expect(await rig.capabilities.antennaCount == 3)
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setAntenna(antenna: index, option: 0)).returnCode == .ok)
        #expect(try await rig.antenna() == index)
        #expect(await mock.recordedWrites == ["AN0\(index);", "ID;", "AN0;"].map { Data($0.utf8) })
        await rig.disconnect()
    }

    @Test(arguments: [1, 2, 3], [0, 1, 2])
    func bridgeReadsMenuOnlyForSelectedANT3(selected: Int, menu: Int) async throws {
        let rig = try RigController(radio: .Yaesu.ftdx3000, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("AN0;".utf8), response: Data("AN0\(selected)0;".utf8))
        await mock.setResponse(for: Data("EX032;".utf8), response: Data("EX032\(menu);".utf8))
        let tx = selected == 3 && menu != 0 ? menu : selected
        let result = await RigctldCommandHandler(rigController: rig).handle(.getAntenna(antenna: 0))
        #expect(result.formatDefault() == "ANT\(tx)\n0\nANT\(tx)\nANT\(selected)\nRPRT 0\n")
        let expected = selected == 3 ? ["AN0;", "EX032;"] : ["AN0;"]
        #expect(await mock.recordedWrites == expected.map { Data($0.utf8) })
        await rig.disconnect()
    }

    @Test(arguments: [0, 4, Int.max])
    func boundsAndBridgeOptionsRejectBeforeIO(index: Int) async throws {
        let rig = try RigController(radio: .Yaesu.ftdx3000, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await #expect(throws: RigError.self) { try await rig.selectAntenna(index) }
        let result = await RigctldCommandHandler(rigController: rig).handle(.setAntenna(antenna: 1, option: 1))
        #expect(result.returnCode == .notSupported)
        #expect(await mock.recordedWrites.isEmpty)
        await rig.disconnect()
    }

    @Test(arguments: ["AN03;", "AN0300;", "AN040;", "AN130;", "AN031;", "AN0x0;"])
    func malformedSelectionDoesNotQueryMenu(reply: String) async throws {
        let (mock, radio) = try await makeRadio()
        await mock.setResponse(for: Data("AN0;".utf8), response: Data(reply.utf8))
        await #expect(throws: RigError.self) { _ = try await radio.ftdx3000AntennaRouting() }
        #expect(await mock.recordedWrites == [Data("AN0;".utf8)])
        await mock.setResponse(for: Data("AN0;".utf8), response: Data("AN020;".utf8))
        #expect(try await radio.getAntenna() == 2)
    }

    @Test(arguments: ["EX032;", "EX0323;", "EX03200;", "EX0331;", "EX032x;"])
    func malformedMenuReleasesGate(reply: String) async throws {
        let (mock, radio) = try await makeRadio()
        await mock.setResponse(for: Data("AN0;".utf8), response: Data("AN030;".utf8))
        await mock.setResponse(for: Data("EX032;".utf8), response: Data(reply.utf8))
        await #expect(throws: RigError.self) { _ = try await radio.ftdx3000AntennaRouting() }
        await mock.setResponse(for: Data("EX032;".utf8), response: Data("EX0322;".utf8))
        let route = try await radio.ftdx3000AntennaRouting()
        #expect(route.current == 2 && route.tx == 2 && route.rx == 3)
    }

    @Test func rejectedSetAndReadTimeoutRecover() async throws {
        let (mock, radio) = try await makeRadio()
        await mock.setChunkedResponse([Data("N;".utf8), Data("ID0462;".utf8)])
        await #expect(throws: RigError.self) { try await radio.selectAntenna(3) }
        await mock.setChunkedResponse([Data("AN030;".utf8)])
        await mock.setShouldThrowOnRead(true)
        await #expect(throws: RigError.self) { _ = try await radio.ftdx3000AntennaRouting() }
        await mock.setShouldThrowOnRead(false)
        await mock.setChunkedResponse([])
        await mock.setResponse(for: Data("AN0;".utf8), response: Data("AN010;".utf8))
        #expect(try await radio.getAntenna() == 1)
    }

    private func makeRadio() async throws -> (MockTransport, YaesuCATProtocol) {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ftdx3000.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.reset()
        return (mock, radio)
    }
}
