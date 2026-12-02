import Foundation
import Testing
@testable import RigControl

@Suite struct TS570SplitStatusTests {
    @Test(arguments: [RadioDefinition.Kenwood.ts570D, .Kenwood.ts570S],
          [("0", "0"), ("0", "1"), ("1", "0"), ("1", "1")])
    func receiverAndTransmitSelectorsDetermineSplit(definition: RadioDefinition, selectors: (String, String)) async throws {
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("FR;".utf8), response: Data("FR\(selectors.0);".utf8))
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT\(selectors.1);".utf8))
        let expected = selectors.0 != selectors.1
        let radio = try #require(await rig.rawProtocol as? KenwoodProtocol)
        let route = try await radio.getSplitRouting()
        #expect(route.enabled == expected && route.txVFO == (selectors.1 == "1" ? .b : .a))
        #expect(await mock.recordedWrites == [Data("FR;".utf8), Data("FT;".utf8)])
        let response = await RigctldCommandHandler(rigController: rig).handle(.getSplitVFO)
        let name = expected ? (selectors.1 == "1" ? "VFOB" : "VFOA") : "currVFO"
        #expect(response.formatDefault() == "\(expected ? 1 : 0)\n\(name)\nRPRT 0\n")
        await rig.disconnect()
    }

    @Test(arguments: [("FR;", "FT1;"), ("FR10;", "FT1;"), ("FR3;", "FT1;"),
                      ("FR0;", "FT;"), ("FR0;", "FT01;"), ("FR0;", "FT3;")])
    func malformedSelectorsReleaseGate(replies: (String, String)) async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Kenwood.ts570D.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connect()
        await mock.setResponse(for: Data("FR;".utf8), response: Data(replies.0.utf8))
        await mock.setResponse(for: Data("FT;".utf8), response: Data(replies.1.utf8))
        await #expect(throws: RigError.self) { _ = try await radio.getSplit() }
        await mock.setResponse(for: Data("FR;".utf8), response: Data("FR0;".utf8))
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT1;".utf8))
        #expect(try await radio.getSplit())
    }

    @Test(arguments: ["0", "2"])
    func memorySplitStateDoesNotRequireMemoryVFO(receive: String) async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Kenwood.ts570S.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connect()
        await mock.setResponse(for: Data("FR;".utf8), response: Data("FR\(receive);".utf8))
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT2;".utf8))
        #expect(try await radio.getSplit() == (receive != "2"))
        await #expect(throws: RigError.self) { _ = try await radio.getSplitRouting() }
    }
}
