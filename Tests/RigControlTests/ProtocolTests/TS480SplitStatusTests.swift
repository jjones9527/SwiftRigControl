import Foundation
import Testing
@testable import RigControl

@Suite struct TS480SplitStatusTests {
    @Test(arguments: [RadioDefinition.Kenwood.ts480SAT, .Kenwood.ts480HX],
          [("0", "0"), ("0", "1"), ("1", "0"), ("1", "1")])
    func selectorsDetermineActualRouting(definition: RadioDefinition, selectors: (String, String)) async throws {
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("FR;".utf8), response: Data("FR\(selectors.0);".utf8))
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT\(selectors.1);".utf8))
        let radio = try #require(await rig.rawProtocol as? KenwoodProtocol)
        let route = try await radio.getSplitRouting()
        let enabled = selectors.0 != selectors.1
        #expect(route.enabled == enabled && route.txVFO == (selectors.1 == "1" ? .b : .a))
        #expect(await mock.recordedWrites == [Data("FR;".utf8), Data("FT;".utf8)])
        let response = await RigctldCommandHandler(rigController: rig).handle(.getSplitVFO)
        #expect(response.formatDefault() == "\(enabled ? 1 : 0)\n\(selectors.1 == "1" ? "VFOB" : "VFOA")\nRPRT 0\n")
        await rig.disconnect()
    }

    @Test(arguments: [RadioDefinition.Kenwood.ts480SAT, .Kenwood.ts480HX], [false, true])
    func memorySplitFlagDoesNotQueryInvalidFT(definition: RadioDefinition, enabled: Bool) async throws {
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        var status = Array(repeating: Character("0"), count: 37)
        status[0] = "I"; status[1] = "F"; status[30] = "2"; status[32] = enabled ? "1" : "0"
        // Manufacturer P2 and P15 are spaces; the final one is significant.
        for index in 13..<18 { status[index] = " " }
        status[36] = " "
        await mock.setResponse(for: Data("IF;".utf8), response: Data((String(status) + ";").utf8))
        #expect(try await rig.isSplitEnabled() == enabled)
        #expect(await mock.recordedWrites == [Data("IF;".utf8)])
        await mock.reset()
        await mock.setResponse(for: Data("FR;".utf8), response: Data("FR2;".utf8))
        let radio = try #require(await rig.rawProtocol as? KenwoodProtocol)
        await #expect(throws: RigError.self) { _ = try await radio.getSplitRouting() }
        #expect(await mock.recordedWrites == [Data("FR;".utf8)])
        await rig.disconnect()
    }

    @Test(arguments: [("FR3;", "FT1;"), ("FR01;", "FT1;"), ("FR0;", "FT3;"),
                      ("FR0;", "FT01;"), ("FR0;", "FT2;")])
    func invalidOrUnrepresentedRoutingReleasesGate(replies: (String, String)) async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Kenwood.ts480HX.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connect()
        await mock.setResponse(for: Data("FR;".utf8), response: Data(replies.0.utf8))
        await mock.setResponse(for: Data("FT;".utf8), response: Data(replies.1.utf8))
        await #expect(throws: RigError.self) { _ = try await radio.getSplitRouting() }
        await mock.setResponse(for: Data("FR;".utf8), response: Data("FR1;".utf8))
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT0;".utf8))
        #expect(try await radio.getSplitRouting().txVFO == .a)
    }

    @Test(arguments: [28, 30, 32, 37])
    func malformedIFIsRejected(field: Int) async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Kenwood.ts480SAT.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connect()
        var status = Array(repeating: Character("0"), count: 37)
        status[0] = "I"; status[1] = "F"
        if field == 37 { status.append("0") } else { status[field] = "x" }
        await mock.setResponse(for: Data("IF;".utf8), response: Data((String(status) + ";").utf8))
        await #expect(throws: RigError.self) { _ = try await radio.getSplit() }
    }
}
