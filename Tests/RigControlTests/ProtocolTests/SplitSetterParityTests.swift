import Foundation
import Testing
@testable import RigControl

@Suite struct SplitSetterParityTests {
    @Test(arguments: [RadioDefinition.Kenwood.ts590S, .Kenwood.ts590SG,
                      .Kenwood.ts890S, .Kenwood.ts2000, .Kenwood.ts850S, .Kenwood.ts870S,
                      .Kenwood.ts480SAT, .Kenwood.ts480HX, .Kenwood.ts450S, .Kenwood.ts690S],
          [false, true])
    func verifiedKenwoodSettersSelectReceiveBeforeTransmit(definition: RadioDefinition, enabled: Bool) async throws {
        let transport = KenwoodSplitStateTransport(transmitB: enabled)
        let radio = try #require(definition.createProtocol(transport: transport) as? KenwoodProtocol)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        // Begin on RX B, with split opposite to the requested state.
        // FR clears split, reproducing the backend's warning that FT must follow FR.
        try await radio.setSplit(enabled)
        #expect(await transport.writes == ["FR0;", "ID;", enabled ? "FT1;" : "FT0;", "ID;"])
        #expect(await transport.receiveB == false)
        #expect(await transport.transmitB == enabled)
        #expect(try await radio.getSplit() == enabled)
    }

    @Test(arguments: [RadioDefinition.Kenwood.ts570D, .Kenwood.ts570S], [false, true])
    func ts570UsesFRToClearSplit(definition: RadioDefinition, enabled: Bool) async throws {
        let transport = KenwoodSplitStateTransport(transmitB: enabled)
        let radio = try #require(definition.createProtocol(transport: transport) as? KenwoodProtocol)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        try await radio.setSplit(enabled)
        let expected = enabled ? ["FR0;", "ID;", "FT1;", "ID;"] : ["FR0;", "ID;"]
        #expect(await transport.writes == expected)
        #expect(await transport.receiveB == false)
        #expect(await transport.transmitB == enabled)
        #expect(try await radio.getSplit() == enabled)
    }

    @Test(arguments: [false, true], [KenwoodLevelProfile.ts480, .noAttenuator])
    func sharingLevelsDoesNotImplicitlyEnableRouting(optIn: Bool, levels: KenwoodLevelProfile) async throws {
        let transport = KenwoodSplitStateTransport()
        let radio = KenwoodProtocol(transport: transport, capabilities: .full,
                                    levelProfile: levels, splitProfile: optIn ? .frFT : nil)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        try await radio.setSplit(true)
        #expect(await transport.writes == (optIn ? ["FR0;", "ID;", "FT1;", "ID;"] : ["FT1;", "ID;"]))
        #expect(try await radio.getSplit() == optIn)
    }

    @Test(arguments: [KenwoodSplitProfile.ts890, .ts990])
    func explicitSplitProfileDoesNotRequireToneOrMeterIdentity(profile: KenwoodSplitProfile) async throws {
        let mock = MockTransport()
        let radio = KenwoodProtocol(transport: mock, capabilities: .full, splitProfile: profile)
        try await radio.connectAnsweringK2()
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID019;".utf8))
        try await radio.setSplit(true)
        let expected = profile == .ts990 ? ["CB0;", "ID;", "TB1;", "ID;"] : ["FR0;", "ID;", "FT1;", "ID;"]
        #expect(await mock.recordedWrites == expected.map { Data($0.utf8) })
        await mock.reset()
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT1;".utf8))
        await mock.setResponse(for: Data("CB;".utf8), response: Data("CB0;".utf8))
        await mock.setResponse(for: Data("TB;".utf8), response: Data("TB1;".utf8))
        let routing = try await radio.getSplitRouting()
        #expect(routing.enabled && routing.txVFO == (profile == .ts990 ? .sub : .b))
        #expect(await mock.recordedWrites == (profile == .ts990 ? ["TB;"] : ["FT;", "TB;"]).map { Data($0.utf8) })
    }

    @Test(arguments: [RadioDefinition.Kenwood.ts450S, .Kenwood.ts690S], [false, true])
    func legacyKenwoodBridgeSetsDefaultReceiveAndTransmit(definition: RadioDefinition, enabled: Bool) async throws {
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connectAnsweringK2()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID019;".utf8))
        let line = enabled ? "S VFOA 1 VFOB" : "\\set_split_vfo 0 VFOB"
        let command = try RigctldCommandParser().parse(line)
        let response = await RigctldCommandHandler(rigController: rig).handle(command)
        #expect(response.formatDefault() == "RPRT 0\n")
        #expect(await mock.recordedWrites == ["FR0;", "ID;", enabled ? "FT1;" : "FT0;", "ID;"].map { Data($0.utf8) })
        await rig.disconnect()
    }

    @Test(arguments: [false, true])
    func ts940UsesDedicatedSplitToggle(enabled: Bool) async throws {
        let transport = KenwoodSplitStateTransport(transmitB: enabled)
        let radio = try #require(RadioDefinition.Kenwood.ts940S.createProtocol(transport: transport) as? KenwoodProtocol)
        try await radio.connectAnsweringK2()
        await transport.resetWrites()
        try await radio.setSplit(enabled)
        #expect(await transport.writes == [enabled ? "SP1;" : "SP0;", "ID;"])
        #expect(await transport.receiveB)
        #expect(try await radio.getSplit() == enabled)
    }

    private func ts990() async throws -> (KenwoodProtocol, MockTransport) {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Kenwood.ts990S.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connectAnsweringK2()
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

    // Icom `S 1 VFOA` / `S 1 Main` is a reverse split since wave 5
    // (IcomReverseSplitTests); `unknown` / `MEM` stay refused there too.
    @Test(arguments: [
        RadioDefinition.Kenwood.ts990S, .Elecraft.k3, .Yaesu.ft991A,
    ], ["VFOA", "Main", "unknown", "MEM"])
    func unimplementedOrUnknownTXTargetsDoNotChangeRadio(definition: RadioDefinition, target: String) async throws {
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connectAnsweringK2()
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
        try await rig.connectAnsweringK2()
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
        try await rig.connectAnsweringK2()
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

/// A minimal RX/TX state model: selecting RX joins TX to it until FT is set.
private actor KenwoodSplitStateTransport: SerialTransport {
    var isOpen = false
    var writes: [String] = []
    var receiveB = true
    var transmitB = true
    init(transmitB: Bool = true) { self.transmitB = transmitB }
    func open() { isOpen = true }
    func close() { isOpen = false }
    func flush() {}
    func resetWrites() { writes.removeAll() }
    func setDTR(_ enabled: Bool) {}
    func setRTS(_ enabled: Bool) {}
    func write(_ data: Data) throws {
        guard isOpen else { throw RigError.notConnected }
        let command = String(decoding: data, as: UTF8.self)
        writes.append(command)
        switch command {
        case "FR0;": receiveB = false; transmitB = false
        case "FR1;": receiveB = true; transmitB = true
        case "FT0;": transmitB = false
        case "FT1;": transmitB = true
        case "SP0;": transmitB = receiveB
        case "SP1;": transmitB = !receiveB
        default: break
        }
    }
    func read(timeout: TimeInterval) async throws -> Data {
        try readUntil(terminator: 0x3B, timeout: timeout)
    }
    func readUntil(terminator: UInt8, timeout: TimeInterval) throws -> Data {
        switch writes.last {
        case "ID;": return Data("ID019;".utf8)
        case "FT;": return Data((transmitB ? "FT1;" : "FT0;").utf8)
        case "FR;": return Data((receiveB ? "FR1;" : "FR0;").utf8)
        case "TB;": return Data((transmitB != receiveB ? "TB1;" : "TB0;").utf8)
        case "IF;":
            var chars = Array(repeating: Character("0"), count: 37)
            chars[0] = "I"; chars[1] = "F"
            chars[30] = receiveB ? "1" : "0"
            chars[32] = transmitB != receiveB ? "1" : "0"
            return Data((String(chars) + ";").utf8)
        default: throw RigError.invalidResponse
        }
    }
}
