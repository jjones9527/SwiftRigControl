import Foundation
import Testing
@testable import RigControl

@Suite struct AdditionalReceiverSettingsTests {
    @Test(arguments: [(KenwoodReceiverSettingsModel.ts590sg, "EX0570000;", "00"),
                      (.ts570d, "EX0570001;", "01"), (.ts2000, "TN01;", "01")])
    func kenwoodToneTableBaseAndStoredIFValue(model: KenwoodReceiverSettingsModel, command: String, raw: String) async throws {
        let mock = MockTransport()
        let radio = KenwoodProtocol(transport: mock, capabilities: .full, receiverSettingsModel: model)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID023;".utf8))
        try await radio.setReceiverSetting(.ctcssTone, value: 670, vfo: .a)
        #expect(await mock.recordedWrites == [Data(command.utf8), Data("ID;".utf8)])
        var fields = Array(repeating: Character("0"), count: 37)
        fields[0] = "I"; fields[1] = "F"
        fields.replaceSubrange(34..<36, with: Array(raw))
        await mock.setResponse(for: Data("IF;".utf8), response: Data((String(fields) + ";").utf8))
        #expect(try await radio.receiverSetting(.ctcssTone, vfo: .a) == 670)
        await mock.setResponse(for: Data("IF;".utf8), response: Data("IFshort;".utf8))
        await #expect(throws: RigError.self) { _ = try await radio.receiverSetting(.ctcssTone, vfo: .a) }
    }

    @Test func ts990TargetsSubToneAndSquelchSeparately() async throws {
        let mock = MockTransport()
        let radio = KenwoodProtocol(transport: mock, capabilities: .full, receiverSettingsModel: .ts990s)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID023;".utf8))
        try await radio.setReceiverSetting(.ctcssTone, value: 670, vfo: .sub)
        try await radio.setReceiverSetting(.ctcssSquelch, value: 670, vfo: .sub)
        #expect(await mock.recordedWrites == [Data("TN100;".utf8), Data("ID;".utf8), Data("CN100;".utf8), Data("ID;".utf8)])
        await mock.setResponse(for: Data("TN1;".utf8), response: Data("TN100;".utf8))
        await mock.setResponse(for: Data("CN1;".utf8), response: Data("CN100;".utf8))
        #expect(try await radio.receiverSetting(.ctcssTone, vfo: .sub) == 670)
        #expect(try await radio.receiverSetting(.ctcssSquelch, vfo: .sub) == 670)
        await mock.setResponse(for: Data("TN1;".utf8), response: Data("TN000;".utf8))
        await #expect(throws: RigError.self) { _ = try await radio.receiverSetting(.ctcssTone, vfo: .sub) }
    }

    @Test(arguments: [false, true])
    func portableDCSValueAndEncoderEnableAreModelSpecific(encoder: Bool) async throws {
        let mock = MockTransport()
        let radio = YaesuPortableCAT(transport: mock, capabilities: .full, dcsCodeEnablesEncoder: encoder)
        try await radio.connect()
        let value = Data([0x00,0x23,0x00,0x23,0x0C])
        let enable = Data([0x0C,0,0,0,0x0A])
        await mock.setResponse(for: value, response: Data([0]))
        await mock.setResponse(for: enable, response: Data([0]))
        try await radio.setReceiverSetting(.dcsCode, value: 23, vfo: .a)
        #expect(await mock.recordedWrites == (encoder ? [value, enable] : [value]))
        let count = await mock.recordedWrites.count
        await #expect(throws: RigError.self) { try await radio.setReceiverSetting(.ctcssTone, value: 885, vfo: .b) }
        await #expect(throws: RigError.self) { _ = try await radio.receiverSetting(.ctcssTone, vfo: .a) }
        #expect(await mock.recordedWrites.count == count)
    }

    @Test func portableToneWritesBothFrequencyFieldsThenEnablesSquelch() async throws {
        let mock = MockTransport()
        let radio = YaesuPortableCAT(transport: mock, capabilities: .full)
        try await radio.connect()
        let value = Data([0x08,0x85,0x08,0x85,0x0B])
        let enable = Data([0x2A,0,0,0,0x0A])
        await mock.setResponse(for: value, response: Data([0]))
        await mock.setResponse(for: enable, response: Data([0]))
        try await radio.setReceiverSetting(.ctcssSquelch, value: 885, vfo: .a)
        #expect(await mock.recordedWrites == [value, enable])
    }

    @Test func ft847ToneUsesCATTableAndRepeaterShiftUsesOpcode() async throws {
        let mock = MockTransport()
        let radio = YaesuFT847CAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        try await radio.setReceiverSetting(.ctcssTone, value: 885, vfo: .a)
        try await radio.setReceiverSetting(.repeaterShift, value: 1, vfo: .a)
        try await radio.setReceiverSetting(.repeaterOffset, value: 600000, vfo: .a)
        #expect(await mock.recordedWrites == [Data([0x0E,0,0,0,0x0B]), Data([0,0,0,0,0x49]), Data([0,0x06,0,0,0xF9])])
        let count = await mock.recordedWrites.count
        await #expect(throws: RigError.self) { try await radio.setReceiverSetting(.ctcssTone, value: 885, vfo: .sub) }
        #expect(await mock.recordedWrites.count == count)
    }

    @Test func orionQueriesCorrectReceiverAndValidatesPrefix() async throws {
        let mock = MockTransport()
        let radio = TenTecOrionProtocol(transport: mock, radioModel: .orionII, capabilities: .full)
        try await radio.connect()
        try await radio.setReceiverSetting(.tuningStep, value: 100, vfo: .sub)
        #expect(await mock.recordedWrites.last == Data("*RSI100\r".utf8))
        await mock.setResponse(for: Data("?RSI\r".utf8), response: Data("@RSI100\r".utf8))
        #expect(try await radio.receiverSetting(.tuningStep, vfo: .sub) == 100)
        await mock.setResponse(for: Data("?RSI\r".utf8), response: Data("@RMI100\r".utf8))
        await #expect(throws: RigError.self) { _ = try await radio.receiverSetting(.tuningStep, vfo: .sub) }
        let count = await mock.recordedWrites.count
        await #expect(throws: RigError.self) { try await radio.setReceiverSetting(.tuningStep, value: 1234, vfo: .a) }
        #expect(await mock.recordedWrites.count == count)
    }

    @Test func pegasusIncrementIsExplicitlyLocalAndModelGated() async throws {
        let mock = MockTransport()
        let radio = TenTecLegacyProtocol(transport: mock, capabilities: .full, supportsLocalTuningStep: true)
        try await radio.connect()
        #expect(try await radio.receiverSetting(.tuningStep, vfo: .a) == 100)
        try await radio.setReceiverSetting(.tuningStep, value: 125, vfo: .a)
        #expect(try await radio.receiverSetting(.tuningStep, vfo: .a) == 125)
        #expect(await mock.recordedWrites.isEmpty)
        let unmapped = TenTecLegacyProtocol(transport: mock, capabilities: .full)
        #expect(await unmapped.readableReceiverSettings.isEmpty)
        await #expect(throws: RigError.self) { try await unmapped.setReceiverSetting(.tuningStep, value: 125, vfo: .a) }
    }

    @Test func ft100DCSAndDirectionUseStatusFields() async throws {
        let mock = MockTransport()
        let radio = YaesuFT100CAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        try await radio.setReceiverSetting(.dcsCode, value: 754, vfo: .a)
        try await radio.setReceiverSetting(.repeaterShift, value: -1, vfo: .a)
        #expect(await mock.recordedWrites == [Data([0,0,0,103,0x91]), Data([0,0,0,1,0x84])])
        var status = Data(repeating: 0, count: 32)
        status[7] = 103; status[8] = 0x04
        await mock.setResponse(for: Data([0,0,0,0,0x10]), response: status)
        #expect(try await radio.receiverSetting(.dcsCode, vfo: .a) == 754)
        #expect(try await radio.receiverSetting(.repeaterShift, vfo: .a) == -1)
        status[7] = 104
        await mock.setResponse(for: Data([0,0,0,0,0x10]), response: status)
        await #expect(throws: RigError.self) { _ = try await radio.receiverSetting(.dcsCode, vfo: .a) }
    }

    @Test(arguments: [(2107, UInt8(0x12)), (2503, UInt8(0x00))])
    func ft847UpperToneRangeUsesManufacturerTable(tone: Int, code: UInt8) async throws {
        let mock = MockTransport()
        let radio = YaesuFT847CAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        try await radio.setReceiverSetting(.ctcssTone, value: tone, vfo: .a)
        #expect(await mock.recordedWrites == [Data([code,0,0,0,0x0B])])
        await #expect(throws: RigError.self) { try await radio.setReceiverSetting(.ctcssTone, value: 2065, vfo: .a) }
    }

    @Test func ft100UpperToneIndexIsNotShiftedByHamlibDuplicates() async throws {
        let mock = MockTransport()
        let radio = YaesuFT100CAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        try await radio.setReceiverSetting(.ctcssTone, value: 2503, vfo: .a)
        #expect(await mock.recordedWrites == [Data([0,0,0,38,0x90])])
        var status = Data(repeating: 0, count: 32)
        status[6] = 38
        await mock.setResponse(for: Data([0,0,0,0,0x10]), response: status)
        #expect(try await radio.receiverSetting(.ctcssTone, vfo: .a) == 2503)
    }
}
