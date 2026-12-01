import Foundation
import Testing
@testable import RigControl

@Suite struct AntennaCatalogCompletionTests {
    @Test(arguments: [RadioDefinition.Icom.ic756(), .Icom.ic756PRO(), .Icom.ic756PROII(), .Icom.ic756PROIII(), .Icom.ic7850(), .Icom.ic7851(), .Icom.ic7760(), .Icom.ic7700(), .Icom.ic7800()])
    func icomOptionFramesPreserveRX(definition: RadioDefinition) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? IcomCIVProtocol)
        try await radio.connect()
        await mock.reset()
        let address = try #require(definition.civAddress)
        let query = Data([0xfe,0xfe,address,0xe0,0x12,0xfd])
        let set = Data([0xfe,0xfe,address,0xe0,0x12,0x01,0x01,0xfd])
        await mock.setResponse(for: query, response: Data([0xfe,0xfe,0xe0,address,0x12,0x00,0x01,0xfd]))
        await mock.setResponse(for: set, response: Data([0xfe,0xfe,0xe0,address,0xfb,0xfd]))
        #expect(try await radio.getAntenna() == 1)
        try await radio.selectAntenna(2)
        #expect(await mock.recordedWrites == [query, query, set])
        await mock.setResponse(for: query, response: Data([0xfe,0xfe,0xe0,address,0x12,0x00,0x02,0xfd]))
        await #expect(throws: RigError.self) { _ = try await radio.getAntenna() }
    }

    @Test(arguments: [RadioDefinition.Icom.ic746(), .Icom.ic746PRO(), .Icom.ic7400(), .Icom.ic7410(), .Icom.ic9100(), .Icom.icR75(), .Icom.icR8600(), .Icom.icR9500(), .Icom.icR6()])
    func icomSimpleFramesAndBounds(definition: RadioDefinition) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? IcomCIVProtocol)
        try await radio.connect()
        await mock.reset()
        let address = try #require(definition.civAddress)
        let query = Data([0xfe,0xfe,address,0xe0,0x12,0xfd])
        let set = Data([0xfe,0xfe,address,0xe0,0x12,0x01,0xfd])
        await mock.setResponse(for: query, response: Data([0xfe,0xfe,0xe0,address,0x12,0x01,0xfd]))
        await mock.setResponse(for: set, response: Data([0xfe,0xfe,0xe0,address,0xfb,0xfd]))
        #expect(try await radio.getAntenna() == 2)
        try await radio.selectAntenna(2)
        #expect(await mock.recordedWrites == [query, set])
        await mock.reset()
        await #expect(throws: RigError.self) { try await radio.selectAntenna(0) }
        await #expect(throws: RigError.self) { try await radio.selectAntenna(4) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test(arguments: [RadioDefinition.Lab599.tx500, .Flex.pihpsdr])
    func shortANAdaptersAreExplicit(definition: RadioDefinition) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID019;".utf8))
        await mock.setResponse(for: Data("AN;".utf8), response: Data("AN2;".utf8))
        try await radio.selectAntenna(2)
        #expect(try await radio.getAntenna() == 2)
        #expect(await mock.recordedWrites == ["AN2;", "ID;", "AN;"].map { Data($0.utf8) })
    }

    @Test(arguments: [RadioDefinition.Icom.ic7850(), .Icom.ic7851()], [1, 2, 3, 4])
    func icomPerPortOptionDoesNotSelectAntenna(definition: RadioDefinition, port: Int) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? IcomCIVProtocol)
        try await radio.connect()
        await mock.reset()
        let address = try #require(definition.civAddress)
        let selector = UInt8(port + 4)
        let query = Data([0xfe,0xfe,address,0xe0,0x1a,0x05,0x03,selector,0xfd])
        await mock.setResponse(for: query, response: Data([0xfe,0xfe,0xe0,address,0x1a,0x05,0x03,selector,1,0xfd]))
        #expect(try await radio.antennaOption(for: port) == 1)
        #expect(await mock.recordedWrites == [query])
    }

    @Test func perPortBridgeReturnsUnknownIndependentRoutes() async throws {
        let definition = RadioDefinition.Icom.ic7851()
        let rig = try RigController(radio: definition, connection: .mock)
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.getAntenna(antenna: 3)).returnCode != .ok)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let address = try #require(definition.civAddress)
        let query = Data([0xfe,0xfe,address,0xe0,0x1a,0x05,0x03,0x07,0xfd])
        await mock.setResponse(for: query, response: Data([0xfe,0xfe,0xe0,address,0x1a,0x05,0x03,0x07,1,0xfd]))
        #expect(await handler.handle(.getAntenna(antenna: 3)).formatDefault() == "ANT3\n1\nANT_UNKNOWN\nANT_UNKNOWN\nRPRT 0\n")
        #expect(await mock.recordedWrites == [query])
        await rig.disconnect()
    }

    @Test(arguments: [TenTecModel.orion, .orionII], [VFO.main, .sub])
    func orionPreservesPeerRXOnlyInput(model: TenTecModel, vfo: VFO) async throws {
        let mock = MockTransport()
        let caps = model == .orion ? RadioCapabilitiesDatabase.tenTecOrion : RadioCapabilitiesDatabase.tenTecOrionII
        let radio = TenTecOrionProtocol(transport: mock, radioModel: model, capabilities: caps)
        try await radio.connect()
        await mock.reset()
        // Main on ANT1, Sub on RX-only ANT3 (and vice versa).
        let state = vfo == .main ? "@KAMNS\r" : "@KASNM\r"
        await mock.setResponse(for: Data("?KA\r".utf8), response: Data(state.utf8))
        #expect(try await radio.antennaRouting(vfo: vfo) == .init(selected: 1, transmit: nil, receive: 1))
        try await radio.selectAntenna(2, vfo: vfo)
        let expected = vfo == .main ? "*KANMS\r" : "*KANSM\r"
        #expect(await mock.recordedWrites == ["?KA\r", "?KA\r", expected].map { Data($0.utf8) })
        await mock.setResponse(for: Data("?KA\r".utf8), response: Data("@KAMMM\r".utf8))
        await #expect(throws: RigError.self) { _ = try await radio.getAntenna() }
    }
}
