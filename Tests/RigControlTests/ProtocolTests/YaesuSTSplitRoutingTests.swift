import Foundation
import Testing
@testable import RigControl

@Suite struct YaesuSTSplitRoutingTests {
    @Test(arguments: [false, true], [false, true])
    func ft710ReadsTransmitSelectionIndependently(split: Bool, transmitB: Bool) async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ft710.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Data("ST;".utf8), response: Data((split ? "ST1;" : "ST0;").utf8))
        await mock.setResponse(for: Data("FT;".utf8), response: Data((transmitB ? "FT1;" : "FT0;").utf8))
        let result = try await radio.getSplitRouting()
        #expect(result.enabled == split)
        #expect(result.txVFO == (transmitB ? .b : .a))
        #expect(await mock.recordedWrites == [Data("ST;".utf8), Data("FT;".utf8)])
    }

    @Test(arguments: [RadioDefinition.Yaesu.ftdx10, .Yaesu.ftdx101D, .Yaesu.ftdx101MP, .Yaesu.ftx1],
          [false, true])
    func fixedRoutesApplyOnlyWhileSplitIsOn(definition: RadioDefinition, split: Bool) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Data("ST;".utf8), response: Data((split ? "ST1;" : "ST0;").utf8))
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT0;".utf8))
        let result = try await radio.getSplitRouting()
        let usesMainSub = definition.model != RadioDefinition.Yaesu.ftdx10.model
        #expect(result.enabled == split)
        #expect(result.txVFO == (usesMainSub ? (split ? .sub : .main) : (split ? .b : .a)))
        #expect(await mock.recordedWrites == (split ? [Data("ST;".utf8)] : [Data("ST;".utf8), Data("FT;".utf8)]))
    }

    @Test(arguments: [RadioDefinition.Yaesu.ftdx101D, .Yaesu.ftdx101MP, .Yaesu.ftx1])
    func splitOffPreservesSubIdentity(definition: RadioDefinition) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.setResponse(for: Data("ST;".utf8), response: Data("ST0;".utf8))
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT1;".utf8))
        let result = try await radio.getSplitRouting()
        #expect(!result.enabled && result.txVFO == .sub)
    }

    @Test(arguments: ["FT;", "FT2;", "FT3;", "FT10;", "FT01;", "FTx;", "ST1;"])
    func malformedTransmitReplyReleasesTransaction(response: String) async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ft710.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.setResponse(for: Data("ST;".utf8), response: Data("ST1;".utf8))
        await mock.setResponse(for: Data("FT;".utf8), response: Data(response.utf8))
        await #expect(throws: RigError.self) { _ = try await radio.getSplitRouting() }
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT0;".utf8))
        #expect(try await radio.getSplitRouting().txVFO == .a)
    }
}
