import Foundation
import Testing
@testable import RigControl

@Suite struct YaesuReceiverSettingsTests {
    private func make(_ model: YaesuReceiverSettingsModel, quirks: YaesuCATProtocol.Quirks = .newcatNoST)
        async throws -> (YaesuCATProtocol, MockTransport) {
        let mock = MockTransport()
        let radio = YaesuCATProtocol(transport: mock, capabilities: .full, receiverSettingsModel: model, quirks: quirks)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0670;".utf8))
        return (radio, mock)
    }

    @Test(arguments: [("MD02;", 100, "FS1;"), ("MD05;", 100, "FS0;"), ("MD04;", 1000, "FS1;")])
    func tuningStepDependsOnMode(reply: String, hz: Int, expected: String) async throws {
        let (radio, mock) = try await make(.ft2000)
        await mock.setResponse(for: Data("MD0;".utf8), response: Data(reply.utf8))
        try await radio.setReceiverSetting(.tuningStep, value: hz, vfo: .a)
        #expect(await mock.recordedWrites == [Data("MD0;".utf8), Data(expected.utf8), Data("ID;".utf8)])
        await mock.setResponse(for: Data("FS;".utf8), response: Data("FS1;".utf8))
        #expect(try await radio.receiverSetting(.tuningStep, vfo: .a) == (reply == "MD02;" ? 100 : 1000))
    }

    @Test(arguments: [YaesuReceiverSettingsModel.ftdx10, .ft710])
    func menuModelsUseDocumentedEXInsteadOfUnavailableFS(model: YaesuReceiverSettingsModel) async throws {
        let (radio, mock) = try await make(model)
        await mock.setResponse(for: Data("MD0;".utf8), response: Data("MD02;".utf8))
        await mock.setResponse(for: Data("EX030501;".utf8), response: Data("EX0305011;".utf8))
        #expect(try await radio.receiverSetting(.tuningStep, vfo: .a) == 10)
        #expect(await mock.recordedWrites == [Data("MD0;".utf8), Data("EX030501;".utf8)])
    }

    @Test(arguments: [(YaesuReceiverSettingsModel.ft891, "CN00008;CT02;"), (.ft2000, "CN008;CT02;")])
    func tonesUseModelSpecificIndexWidth(model: YaesuReceiverSettingsModel, expected: String) async throws {
        let (radio, mock) = try await make(model)
        try await radio.setReceiverSetting(.ctcssTone, value: 885, vfo: .a)
        #expect(await mock.recordedWrites == [Data(expected.utf8), Data("ID;".utf8)])
        let query = model == .ft891 ? "CN00;" : "CN0;"
        let response = model == .ft891 ? "CN00008;" : "CN008;"
        await mock.setResponse(for: Data(query.utf8), response: Data(response.utf8))
        #expect(try await radio.receiverSetting(.ctcssTone, vfo: .a) == 885)
    }

    @Test func squelchSetsDecodeModeAfterToneUnderSameCall() async throws {
        let (radio, mock) = try await make(.ftdx10)
        try await radio.setReceiverSetting(.ctcssSquelch, value: 885, vfo: .a)
        #expect(await mock.recordedWrites == [Data("CN00008;CT02;".utf8), Data("ID;".utf8), Data("CT01;".utf8), Data("ID;".utf8)])
    }

    @Test(arguments: [(YaesuReceiverSettingsModel.ft450, "FA029000000;", "EX050006;", 600000),
                      (.ft891, "FA029000000;", "EX09040600;", 600000),
                      (.ftdx10, "FA050000000;", "EX0103180600;", 600000)])
    func repeaterOffsetsUseModelAndBandMenus(model: YaesuReceiverSettingsModel, frequency: String, command: String, hz: Int) async throws {
        let (radio, mock) = try await make(model)
        await mock.setResponse(for: Data("FA;".utf8), response: Data(frequency.utf8))
        try await radio.setReceiverSetting(.repeaterOffset, value: hz, vfo: .a)
        #expect(await mock.recordedWrites == [Data("FA;".utf8), Data(command.utf8), Data("ID;".utf8)])
    }

    @Test func offBandOffsetReadIsZeroButWriteIsUnsupported() async throws {
        let (radio, mock) = try await make(.ft891)
        await mock.setResponse(for: Data("FA;".utf8), response: Data("FA014074000;".utf8))
        #expect(try await radio.receiverSetting(.repeaterOffset, vfo: .a) == 0)
        await #expect(throws: RigError.self) { try await radio.setReceiverSetting(.repeaterOffset, value: 600000, vfo: .a) }
        #expect(await mock.recordedWrites == [Data("FA;".utf8), Data("FA;".utf8)])
    }

    @Test(arguments: ["FS2;", "FS01;", "FT1;"])
    func malformedFastStepReplyIsRejected(response: String) async throws {
        let (radio, mock) = try await make(.ft2000)
        await mock.setResponse(for: Data("MD0;".utf8), response: Data("MD02;".utf8))
        await mock.setResponse(for: Data("FS;".utf8), response: Data(response.utf8))
        await #expect(throws: RigError.self) { _ = try await radio.receiverSetting(.tuningStep, vfo: .a) }
    }

    @Test func unsupportedReceiverAndInexactInputDoNotWrite() async throws {
        let (radio, mock) = try await make(.ft450)
        for (setting, value, vfo) in [(ReceiverSetting.ctcssTone, 885, VFO.b), (.repeaterOffset, 600001, .a),
                                      (.ctcssTone, 886, .a), (.tuningStep, 25, .a), (.dcsCode, 23, .a)] {
            await #expect(throws: RigError.self) { try await radio.setReceiverSetting(setting, value: value, vfo: vfo) }
        }
        #expect(await mock.recordedWrites.isEmpty)
    }
}
