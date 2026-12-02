import Testing
@testable import RigControl

/// A Hamlib hook alone does not establish a usable manufacturer command.
@Suite struct IcomReceiverSettingExceptionsTests {
    @Test(arguments: [
        (IcomRadioModel.ic718, ReceiverSetting.tuningStep, false),
        (.ic7200, .ctcssTone, false), (.ic7200, .ctcssTone, true),
        (.ic7200, .ctcssSquelch, false), (.ic7200, .ctcssSquelch, true),
        (.icf8101, .tuningStep, false), (.icf8101, .tuningStep, true),
    ])
    func unavailableCommandsFailBeforeIO(value: (IcomRadioModel, ReceiverSetting, Bool)) async throws {
        let definition: RadioDefinition
        switch value.0 {
        case .ic718: definition = .Icom.ic718()
        case .ic7200: definition = .Icom.ic7200()
        default: definition = .Icom.icF8101()
        }
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? IcomCIVProtocol)
        try await radio.connect()
        let before = await mock.recordedWrites.count
        if value.2 {
            #expect(await radio.writableReceiverSettings.contains(value.1) == false)
            await #expect(throws: RigError.self) {
                try await radio.setReceiverSetting(value.1, value: 1000, vfo: .a)
            }
        } else {
            #expect(await radio.readableReceiverSettings.contains(value.1) == false)
            await #expect(throws: RigError.self) { _ = try await radio.receiverSetting(value.1, vfo: .a) }
        }
        #expect(await mock.recordedWrites.count == before)
    }
}
