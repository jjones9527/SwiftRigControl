import Foundation
import Testing
@testable import RigControl

@Suite struct ReceiverSettingsTests {
    private func make(_ model: IcomRadioModel = .ic7300) async throws -> (IcomCIVProtocol, MockTransport) {
        let mock = MockTransport()
        let radio = IcomCIVProtocol(transport: mock, civAddress: 0x94, radioModel: model,
            commandSet: StandardIcomCommandSet.ic7300, capabilities: RadioCapabilitiesDatabase.Icom.ic7300)
        try await radio.connect()
        return (radio, mock)
    }

    private func request(_ payload: [UInt8]) -> Data { Data([0xFE, 0xFE, 0x94, 0xE0] + payload + [0xFD]) }
    private func reply(_ payload: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, 0x94] + payload + [0xFD]) }

    @Test(arguments: [
        (IcomRadioModel.ic7300, 5000, UInt8(3)), (.ic9700, 5000, UInt8(4)),
        (.ic7100, 6250, UInt8(4)), (.icr8600, 5000, UInt8(5)),
    ])
    func tuningStepsUsePerModelTables(model: IcomRadioModel, hz: Int, code: UInt8) async throws {
        let (radio, mock) = try await make(model)
        try await radio.setReceiverSetting(.tuningStep, value: hz, vfo: .a)
        #expect(await mock.recordedWrites.last == request([0x10, code]))
        await mock.setResponse(for: request([0x10]), response: reply([0x10, code]))
        #expect(try await radio.receiverSetting(.tuningStep, vfo: .a) == hz)
    }

    @Test(arguments: [
        (ReceiverSetting.ctcssTone, [UInt8(0x1B), 0x00]), (.ctcssSquelch, [0x1B, 0x01]),
    ])
    func toneFrequencyUnitsAndIndependentCommands(setting: ReceiverSetting, command: [UInt8]) async throws {
        let (radio, mock) = try await make()
        try await radio.setReceiverSetting(setting, value: 885, vfo: .a)
        #expect(await mock.recordedWrites.last == request(command + [0x00, 0x08, 0x85]))
        await mock.setResponse(for: request(command), response: reply(command + [0x00, 0x08, 0x85]))
        #expect(try await radio.receiverSetting(setting, vfo: .a) == 885)
        #expect(await mock.recordedWrites.allSatisfy { !$0.contains(0x16) })
    }

    @Test(arguments: [-1, 0, 1])
    func repeaterShiftDirectionIsSeparateFromOffset(value: Int) async throws {
        let (radio, mock) = try await make(.ic9700)
        let code: UInt8 = value == 0 ? 0x10 : value < 0 ? 0x11 : 0x12
        try await radio.setReceiverSetting(.repeaterShift, value: value, vfo: .a)
        #expect(await mock.recordedWrites.last == request([0x0F, code]))
        await mock.setResponse(for: request([0x0F]), response: reply([0x0F, code]))
        #expect(try await radio.receiverSetting(.repeaterShift, vfo: .a) == value)
    }

    @Test func repeaterOffsetUsesLittleEndianBCDAndExactHundreds() async throws {
        let (radio, mock) = try await make(.ic9700)
        try await radio.setReceiverSetting(.repeaterOffset, value: 600000, vfo: .a)
        #expect(await mock.recordedWrites.last == request([0x0D, 0x00, 0x60, 0x00]))
        await mock.setResponse(for: request([0x0C]), response: reply([0x0C, 0x00, 0x60, 0x00]))
        #expect(try await radio.receiverSetting(.repeaterOffset, vfo: .a) == 600000)
        let before = await mock.recordedWrites.count
        for value in [-100, 600001, 100000000] {
            await #expect(throws: RigError.self) { try await radio.setReceiverSetting(.repeaterOffset, value: value, vfo: .a) }
        }
        #expect(await mock.recordedWrites.count == before)
    }

    @Test func dcsCodeExcludesPolarityFromValueAndWritesNormalPolarity() async throws {
        let (radio, mock) = try await make(.ic7000)
        try await radio.setReceiverSetting(.dcsCode, value: 23, vfo: .a)
        #expect(await mock.recordedWrites.last == request([0x1B, 0x02, 0x00, 0x00, 0x23]))
        await mock.setResponse(for: request([0x1B, 0x02]), response: reply([0x1B, 0x02, 0x11, 0x00, 0x23]))
        #expect(try await radio.receiverSetting(.dcsCode, vfo: .a) == 23)
    }

    @Test(arguments: [[UInt8(0x1B), 0x00, 0, 0xFA, 0], [0x1B, 0x01, 0, 8, 0x85],
                      [0x1B, 0x00, 8, 0x85], [0x1B, 0x00, 0, 8, 0x86], [0xFB]])
    func rejectsWrongToneCommandWidthBCDAndOffTableValues(payload: [UInt8]) async throws {
        let (radio, mock) = try await make()
        await mock.setResponse(for: request([0x1B, 0]), response: reply(payload))
        await #expect(throws: RigError.self) { _ = try await radio.receiverSetting(.ctcssTone, vfo: .a) }
    }

    @Test func unsupportedDirectionsAndInvalidValuesDoNotWrite() async throws {
        let (radio, mock) = try await make(.ic7000)
        let before = await mock.recordedWrites.count
        #expect(await radio.writableReceiverSettings.contains(.tuningStep))
        #expect(await radio.readableReceiverSettings.contains(.tuningStep) == false)
        await #expect(throws: RigError.self) { _ = try await radio.receiverSetting(.tuningStep, vfo: .a) }
        await #expect(throws: RigError.self) { try await radio.setReceiverSetting(.ctcssTone, value: 886, vfo: .b) }
        await #expect(throws: RigError.self) { try await radio.setReceiverSetting(.dcsCode, value: 999, vfo: .a) }
        #expect(await mock.recordedWrites.count == before)
    }

    @Test func mappedReadTablesAreUnambiguousAndNonempty() {
        for profile in IcomReceiverSettingsProfile.models.values {
            if profile.read.contains(.tuningStep) {
                #expect(!profile.steps.isEmpty)
                #expect(Set(profile.steps.values).count == profile.steps.count)
            }
            #expect((1...4).contains(profile.offsetBytes))
        }
        #expect(IcomReceiverSettingsProfile.models[.id52]?.read.contains(.tuningStep) == false)
        #expect(IcomReceiverSettingsProfile.models[.id52]?.tones.count == 50)
        #expect(IcomReceiverSettingsProfile.models[.id52]?.codes.count == 104)
    }

    @Test(arguments: ["N VFOB 5000", "\\set_ts VFOB 5000"])
    func parserPreservesRequestedVFO(command: String) throws {
        #expect(try RigctldCommandParser().parse(command) == .setReceiverSetting(.tuningStep, value: 5000, vfo: .b))
    }

    @Test(arguments: ["N -1", "N 5000 junk", "n junk", "\\get_ts VFOB junk", "R 1", "O -600000", "C 88.5"])
    func parserRejectsMalformedSettings(command: String) {
        #expect(throws: RigctldCommandParser.ParseError.self) { _ = try RigctldCommandParser().parse(command) }
    }

    @Test(arguments: ReceiverSetting.allCases)
    func longCommandsAndResponseFraming(setting: ReceiverSetting) throws {
        let command = try RigctldCommandParser().parse("\\get_" + setting.rawValue)
        #expect(command == .getReceiverSetting(setting, vfo: .a))
        let response = RigctldResponse(data: ["1"], command: command, suppressRPRTTrailer: true)
        #expect(response.formatDefault() == "1\n")
        #expect(response.formatExtended() == "get_\(setting.rawValue):\n\(setting.fieldLabel): 1\nRPRT 0\n")
    }
}
