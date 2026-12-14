import Foundation
import Testing
@testable import RigControl

@Suite struct YaesuSpecialReceiverSettingsTests {
    private func make(_ model: YaesuReceiverSettingsModel = .ftx1) async throws -> (YaesuCATProtocol, MockTransport) {
        let mock = MockTransport()
        let radio = YaesuCATProtocol(transport: mock, capabilities: .full, receiverSettingsModel: model,
                                    quirks: model == .ftx1 ? .ftx1 : .newcatNoST)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0670;".utf8))
        return (radio, mock)
    }

    @Test(arguments: [("MD02;", 20, "EX0306012;"), ("MD06;", 5, "EX0306020;"),
                      ("MD04;", 6250, "EX0306031;"), ("MD0B;", 0, "EX0306036;")])
    func ftx1ModeDependentMenuSteps(mode: String, hz: Int, command: String) async throws {
        // Checked EX exchange (Hamlib d737b6f90 / 7794ae412): AI;, setting,
        // read-back, ID;. More cases in FTX1ExchangeTests.
        let (radio, mock) = try await makeFTX1()
        let query = String(command.dropLast(2)) + ";"
        await mock.script("MD0;", [mode])
        await mock.script(query, [command])
        try await radio.setReceiverSetting(.tuningStep, value: hz, vfo: .a)
        #expect(await mock.writes == ["MD0;", "AI;", command, query, "ID;"])
        #expect(try await radio.receiverSetting(.tuningStep, vfo: .a) == hz)
    }

    private func makeFTX1() async throws -> (YaesuCATProtocol, FTX1Radio) {
        let mock = FTX1Radio()
        let radio = YaesuCATProtocol(transport: mock, capabilities: .full, receiverSettingsModel: .ftx1, quirks: .ftx1)
        try await radio.connect()
        await mock.clearWrites()
        return (radio, mock)
    }

    @Test(arguments: [(ReceiverSetting.ctcssTone, 885, "CN00008;"), (.ctcssSquelch, 885, "CN00008;"),
                      (.dcsCode, 23, "CN01000;"), (.dcsSquelch, 754, "CN01103;")])
    func ftx1ValueWritesEscapeMemoryAndPreserveEnableState(setting: ReceiverSetting, value: Int, command: String) async throws {
        let (radio, mock) = try await make()
        try await radio.setReceiverSetting(setting, value: value, vfo: .a)
        #expect(await mock.recordedWrites == [Data("SV0;".utf8), Data("ID;".utf8), Data(command.utf8), Data("ID;".utf8)])
        let query = String(command.prefix(4)) + ";"
        await mock.setResponse(for: Data(query.utf8), response: Data(command.utf8))
        #expect(try await radio.receiverSetting(setting, vfo: .a) == value)
    }

    @Test(arguments: [("FA145500000;", 600000, "EX0103180012;"), ("FA433500000;", 5000000, "EX0103190100;"),
                      ("FA029000000;", 600000, "EX0103160600;")])
    func ftx1RepeaterOffsetUnitsDependOnBand(frequency: String, hz: Int, command: String) async throws {
        let (radio, mock) = try await makeFTX1()
        let query = String(command.prefix(8)) + ";"
        await mock.script("FA;", [frequency])
        await mock.script(query, [command])
        try await radio.setReceiverSetting(.repeaterOffset, value: hz, vfo: .a)
        #expect(await mock.writes == ["FA;", "AI;", command, query, "ID;"])
    }

    @Test(arguments: [VFO.a, .b], ["RI00000000;", "RI00000001;", "RI00000002;", "RI000000001;"])
    func ftx1DCDQueriesReceiverAndRejectsInvalidP8(vfo: VFO, response: String) async throws {
        let (radio, mock) = try await make()
        let query = Data("RI\(vfo == .b ? 1 : 0);".utf8)
        await mock.setResponse(for: query, response: Data(response.utf8))
        if response == "RI00000000;" || response == "RI00000001;" {
            #expect(try await radio.getDCD(vfo: vfo) == (response == "RI00000001;"))
        } else { await #expect(throws: RigError.self) { _ = try await radio.getDCD(vfo: vfo) } }
        #expect(await mock.recordedWrites == [query])
    }

    @Test func ftx1InvalidToneOrUnmappedReceiverDoesNotWrite() async throws {
        let (radio, mock) = try await make()
        await #expect(throws: RigError.self) { try await radio.setReceiverSetting(.ctcssTone, value: 0, vfo: .a) }
        await #expect(throws: RigError.self) { try await radio.setReceiverSetting(.dcsCode, value: 23, vfo: .b) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func ft991DCSAndDisabledReadback() async throws {
        let (radio, mock) = try await make(.ft991a)
        try await radio.setReceiverSetting(.dcsCode, value: 23, vfo: .a)
        #expect(await mock.recordedWrites == [Data("CN01000;CT04;".utf8), Data("ID;".utf8)])
        await mock.setResponse(for: Data("MD0;".utf8), response: Data("MD04;".utf8))
        await mock.setResponse(for: Data("CT0;".utf8), response: Data("CT04;".utf8))
        await mock.setResponse(for: Data("CN01;".utf8), response: Data("CN01000;".utf8))
        #expect(try await radio.receiverSetting(.dcsCode, vfo: .a) == 23)
        await mock.setResponse(for: Data("CT0;".utf8), response: Data("CT00;".utf8))
        #expect(try await radio.receiverSetting(.dcsSquelch, vfo: .a) == 0)
    }

    @Test func ft991SquelchToneFollowsManufacturerCNFormat() async throws {
        let (radio, mock) = try await make(.ft991a)
        await mock.setResponse(for: Data("MD0;".utf8), response: Data("MD04;".utf8))
        try await radio.setReceiverSetting(.ctcssSquelch, value: 885, vfo: .a)
        #expect(await mock.recordedWrites == [Data("MD0;".utf8), Data("CN00008;CT01;".utf8), Data("ID;".utf8)])
    }
}
