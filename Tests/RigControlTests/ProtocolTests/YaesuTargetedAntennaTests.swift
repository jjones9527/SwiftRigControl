import Foundation
import Testing
@testable import RigControl

@Suite struct YaesuTargetedAntennaTests {
    @Test(arguments: [RadioDefinition.Yaesu.ftdx5000, .Yaesu.ftdx9000, .Yaesu.ftdx101D, .Yaesu.ftdx101MP], [VFO.main, .sub, .a, .b])
    func explicitTargetUsesReceiverDigit(definition: RadioDefinition, vfo: VFO) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.reset()
        let r = vfo == .main || vfo == .a ? 0 : 1
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0670;".utf8))
        await mock.setResponse(for: Data("AI;".utf8), response: Data("AI0;".utf8))
        await mock.setResponse(for: Data("AN\(r);".utf8), response: Data("AN\(r)20;".utf8))
        try await radio.selectAntenna(2, vfo: vfo)
        #expect(try await radio.antennaRouting(vfo: vfo) == .init(selected: 2, transmit: 2, receive: 2))
        let verification = definition.model == "FTDX-9000" ? "AI;" : "ID;"
        #expect(await mock.recordedWrites == ["AN\(r)2;", verification, "AN\(r);"].map { Data($0.utf8) })
    }

    @Test(arguments: [RadioDefinition.Yaesu.ftdx5000, .Yaesu.ftdx9000], [1, 2, 3, 4])
    func rxFlagDoesNotReplaceTX(definition: RadioDefinition, tx: Int) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.setResponse(for: Data("AN1;".utf8), response: Data("AN1\(tx)1;".utf8))
        #expect(try await radio.antennaRouting(vfo: .sub) == .init(selected: tx, transmit: tx, receive: 5))
    }

    @Test(arguments: [RadioDefinition.Yaesu.ftdx101D, .Yaesu.ftdx101MP], [0, 1, 2, 3])
    func ambiguousANT3FirmwareDoesNotInventTX(definition: RadioDefinition, menu: Int) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.setResponse(for: Data("AN1;".utf8), response: Data("AN130;".utf8))
        await mock.setResponse(for: Data("EX030103;".utf8), response: Data("EX030103\(menu);".utf8))
        #expect(try await radio.antennaRouting(vfo: .sub) == .init(selected: 3, transmit: menu == 0 ? 3 : nil, receive: 3))
    }

    @Test(arguments: [RadioDefinition.Yaesu.ft2000, .Yaesu.ftdx5000, .Yaesu.ftdx9000], [true, false])
    func rxSetVerifiesPostcondition(definition: RadioDefinition, enabled: Bool) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.reset()
        let verify = definition.model == "FTDX-9000" ? "AI0;" : "ID0670;"
        await mock.setChunkedResponse(["AN01\(enabled ? 0 : 1);", verify, "AN01\(enabled ? 1 : 0);"].map { Data($0.utf8) })
        try await radio.setReceiveAntenna(enabled)
        #expect(await mock.recordedWrites == ["AN0;", "AN0\(enabled ? 5 : 1);", definition.model == "FTDX-9000" ? "AI;" : "ID;", "AN0;"].map { Data($0.utf8) })
    }

    @Test func uncertainRXDeliveryIsNeverResent() async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ft2000.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.reset()
        await mock.setChunkedResponse(["AN010;", "?;", "ID0251;"].map { Data($0.utf8) })
        await #expect(throws: RigError.self) { try await radio.setReceiveAntenna(true) }
        #expect(await mock.recordedWrites == ["AN0;", "AN05;", "ID;"].map { Data($0.utf8) })
        await mock.setResponse(for: Data("AN0;".utf8), response: Data("AN011;".utf8))
        #expect(try await radio.getAntenna() == 1)
    }

    @Test func unchangedRXIsReadOnlyAndUnmetPostconditionFails() async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ft2000.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Data("AN0;".utf8), response: Data("AN011;".utf8))
        try await radio.setReceiveAntenna(true)
        #expect(await mock.recordedWrites == [Data("AN0;".utf8)])
        await mock.setChunkedResponse(["AN010;", "ID0251;", "AN010;"].map { Data($0.utf8) })
        await #expect(throws: RigError.self) { try await radio.setReceiveAntenna(true) }
    }

    @Test func targetingAndBoundsRejectBeforeIO() async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ft950.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.reset()
        await #expect(throws: RigError.self) { try await radio.selectAntenna(1, vfo: .sub) }
        await #expect(throws: RigError.self) { _ = try await radio.antennaRouting(vfo: .sub) }
        await #expect(throws: RigError.self) { try await radio.setReceiveAntenna(true) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func bridgeCurrentReceiverReadsVSBeforeAntenna() async throws {
        let rig = try RigController(radio: .Yaesu.ftdx5000, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("VS;".utf8), response: Data("VS1;".utf8))
        await mock.setResponse(for: Data("AN1;".utf8), response: Data("AN120;".utf8))
        let result = await RigctldCommandHandler(rigController: rig).handle(.getAntenna(antenna: 0))
        #expect(result.formatDefault() == "ANT2\n0\nANT2\nANT2\nRPRT 0\n")
        #expect(await mock.recordedWrites == ["VS;", "AN1;"].map { Data($0.utf8) })
        await rig.disconnect()
    }

    @Test func bridgeKeepsSubTargetAndParserRejectsExtras() async throws {
        let parser = RigctldCommandParser()
        let command = try parser.parse("\\get_ant Sub 0")
        guard case .getAntennaForVFO(vfo: "Sub", antenna: 0) = command else { Issue.record("Target lost"); return }
        #expect(throws: RigctldCommandParser.ParseError.self) { try parser.parse("Y Sub 1 0 extra") }
        let rig = try RigController(radio: .Yaesu.ftdx5000, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("AN1;".utf8), response: Data("AN141;".utf8))
        #expect(await RigctldCommandHandler(rigController: rig).handle(command).formatDefault() == "ANT4\n0\nANT4\nANT5\nRPRT 0\n")
        #expect(await mock.recordedWrites == [Data("AN1;".utf8)])
        await rig.disconnect()
    }
}
