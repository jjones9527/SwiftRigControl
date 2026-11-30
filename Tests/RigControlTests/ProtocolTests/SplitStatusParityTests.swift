import Foundation
import Testing
@testable import RigControl

@Suite struct SplitStatusParityTests {
    @Test(arguments: [false, true])
    func ts890DirectStatusDoesNotRequireRepresentableTransmitVFO(split: Bool) async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Kenwood.ts890S.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT3;".utf8))
        await mock.setResponse(for: Data("TB;".utf8), response: Data((split ? "TB1;" : "TB0;").utf8))
        #expect(try await radio.getSplit() == split)
        #expect(await mock.recordedWrites == [Data("TB;".utf8)])
        await #expect(throws: RigError.self) { _ = try await radio.getSplitRouting() }
    }

    @Test(arguments: ["TB;", "TB2;", "TB10;", "TB01;", "TBx;"])
    func ts890DirectStatusRejectsMalformedTBAndReleasesGate(reply: String) async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Kenwood.ts890S.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connect()
        await mock.setResponse(for: Data("TB;".utf8), response: Data(reply.utf8))
        await #expect(throws: RigError.self) { _ = try await radio.getSplit() }
        await mock.setResponse(for: Data("TB;".utf8), response: Data("TB1;".utf8))
        #expect(try await radio.getSplit())
    }

    @Test(arguments: [false, true], [false, true])
    func ts890UsesIndependentFTAndTB(split: Bool, transmitB: Bool) async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Kenwood.ts890S.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Data("FT;".utf8), response: Data((transmitB ? "FT1;" : "FT0;").utf8))
        await mock.setResponse(for: Data("TB;".utf8), response: Data((split ? "TB1;" : "TB0;").utf8))
        let result = try await radio.getSplitRouting()
        #expect(result.enabled == split && result.txVFO == (transmitB ? .b : .a))
        #expect(await mock.recordedWrites == [Data("FT;".utf8), Data("TB;".utf8)])
        #expect(try await radio.getSplit() == split)
    }

    @Test(arguments: [("FT;", "TB1;"), ("FT01;", "TB1;"), ("FT2;", "TB1;"),
                      ("FT3;", "TB1;"), ("FT1;", "TB2;"), ("FT1;", "TB10;")])
    func ts890RejectsInvalidOrUnrepresentedRouting(replies: (String, String)) async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Kenwood.ts890S.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connect()
        await mock.setResponse(for: Data("FT;".utf8), response: Data(replies.0.utf8))
        await mock.setResponse(for: Data("TB;".utf8), response: Data(replies.1.utf8))
        await #expect(throws: RigError.self) { _ = try await radio.getSplitRouting() }
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT0;".utf8))
        await mock.setResponse(for: Data("TB;".utf8), response: Data("TB0;".utf8))
        #expect(try await !radio.getSplit())
    }

    private func kenwoodStatus(rx: Character = "0", split: Character = "0", tx: Character = "0") -> Data {
        var chars = Array(repeating: Character("0"), count: 37)
        chars[0] = "I"
        chars[1] = "F"
        chars[28] = tx
        chars[30] = rx
        chars[32] = split
        return Data((String(chars) + ";").utf8)
    }

    @Test(arguments: [false, true], [false, true])
    func kenwoodSplitFlagIsIndependentOfSelectedVFO(receiveB: Bool, split: Bool) async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Kenwood.ts590SG.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Data("IF;".utf8), response: kenwoodStatus(rx: receiveB ? "1" : "0", split: split ? "1" : "0"))
        // FT deliberately contradicts the split flag. It selects a TX VFO.
        await mock.setResponse(for: Data("FT;".utf8), response: Data((split ? "FT0;" : "FT1;").utf8))
        #expect(try await radio.getSplit() == split)
        #expect(await mock.recordedWrites == [Data("IF;".utf8)])
    }

    @Test(arguments: [28, 30, 32])
    func kenwoodRejectsMalformedRoutingAndReleasesGate(field: Int) async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Kenwood.ts590SG.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connect()
        var invalid = kenwoodStatus()
        invalid[field] = 0x78 // ASCII x
        await mock.setResponse(for: Data("IF;".utf8), response: invalid)
        await #expect(throws: RigError.self) { _ = try await radio.getSplit() }
        await #expect(throws: RigError.self) { _ = try await radio.getSplitRouting() }
        await mock.setResponse(for: Data("IF;".utf8), response: kenwoodStatus(split: "1"))
        #expect(try await radio.getSplit())
    }

    @Test(arguments: [false, true])
    func ts990DirectGetterUsesTB(split: Bool) async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Kenwood.ts990S.createProtocol(transport: mock) as? KenwoodProtocol)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Data("CB;".utf8), response: Data("CB0;".utf8))
        await mock.setResponse(for: Data("TB;".utf8), response: Data((split ? "TB1;" : "TB0;").utf8))
        #expect(try await radio.getSplit() == split)
        #expect(await mock.recordedWrites == [Data("TB;".utf8)])
    }

    @Test(arguments: [(RadioDefinition.Yaesu.ftdx3000, 2), (.Yaesu.ftdx9000, 0)],
          [(false, false), (false, true), (true, false), (true, true)])
    func yaesuComparesTransmitAndReceiveVFO(fixture: (RadioDefinition, Int), selection: (Bool, Bool)) async throws {
        let (receiveB, transmitB) = selection
        let mock = MockTransport()
        let radio = try #require(fixture.0.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.reset()
        let digit = fixture.1 + (transmitB ? 1 : 0)
        await mock.setResponse(for: Data("VS;".utf8), response: Data((receiveB ? "VS1;" : "VS0;").utf8))
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT\(digit);".utf8))
        #expect(try await radio.getSplit() == (receiveB != transmitB))
        #expect(await mock.recordedWrites == [Data("VS;".utf8), Data("FT;".utf8)])
    }

    @Test(arguments: ["ST;", "ST2;", "ST3;", "STx;", "ST10;", "ST01;", "FT1;"])
    func ordinarySTRejectsUnknownAndTrailingValues(response: String) async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ft710.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.setResponse(for: Data("VS;".utf8), response: Data("VS0;".utf8))
        await mock.setResponse(for: Data("ST;".utf8), response: Data(response.utf8))
        await #expect(throws: RigError.self) { _ = try await radio.getSplit() }
        await #expect(throws: RigError.self) { _ = try await radio.getSplitRouting() }
        await mock.setResponse(for: Data("ST;".utf8), response: Data("ST1;".utf8))
        #expect(try await radio.getSplit())
    }

    @Test(arguments: ["FT;", "FT10;", "FT01;", "FT4;", "FTx;"])
    func transmitSelectorMustHaveExactWidth(response: String) async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ft991A.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.setResponse(for: Data("FT;".utf8), response: Data(response.utf8))
        await #expect(throws: RigError.self) { _ = try await radio.getSplit() }
        await #expect(throws: RigError.self) { _ = try await radio.getSplitRouting() }
    }

    @Test func ft891OffsetSplitIsModelSpecificAndExactWidth() async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ft891.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.setResponse(for: Data("ST;".utf8), response: Data("ST2;".utf8))
        #expect(try await radio.getSplit())
        #expect(try await radio.getSplitRouting().enabled)
        for response in ["ST20;", "ST02;", "ST3;", "STx;"] {
            await mock.setResponse(for: Data("ST;".utf8), response: Data(response.utf8))
            await #expect(throws: RigError.self) { _ = try await radio.getSplit() }
        }
    }
}
