import Foundation
import Testing
@testable import RigControl

/// Manufacturer-backed mappings absent from the earlier AGC implementation.
@Suite struct IcomManufacturerAGCTests {
    private func make(_ model: IcomRadioModel) async throws -> (IcomCIVProtocol, MockTransport) {
        let mock = MockTransport()
        let definition = model == .ic9100 ? RadioDefinition.Icom.ic9100() : RadioDefinition.Icom.ic905()
        let radio = try #require(definition.createProtocol(transport: mock) as? IcomCIVProtocol)
        try await radio.connect()
        return (radio, mock)
    }

    private func request(_ model: IcomRadioModel, _ payload: [UInt8]) -> Data {
        Data([0xFE, 0xFE, model.defaultCIVAddress, 0xE0] + payload + [0xFD])
    }

    private func reply(_ model: IcomRadioModel, _ payload: [UInt8]) -> Data {
        Data([0xFE, 0xFE, 0xE0, model.defaultCIVAddress] + payload + [0xFD])
    }

    @Test(arguments: [IcomRadioModel.ic905, .ic9100], [
        (AGCSpeed.fast, UInt8(1)), (.medium, UInt8(2)), (.slow, UInt8(3)),
    ])
    func manufacturerSpeedBytes(model: IcomRadioModel, value: (AGCSpeed, UInt8)) async throws {
        let (radio, mock) = try await make(model)
        try await radio.setAGC(value.0)
        #expect(await mock.recordedWrites.last == request(model, [0x16, 0x12, value.1]))
        await mock.setResponse(for: request(model, [0x16, 0x12]),
                               response: reply(model, [0x16, 0x12, value.1]))
        #expect(try await radio.getAGC() == value.0)
    }

    @Test(arguments: [IcomRadioModel.ic905, .ic9100], [AGCSpeed.off, .auto, .superfast])
    func unsupportedSpeedsIssueNoCommands(model: IcomRadioModel, speed: AGCSpeed) async throws {
        let (radio, mock) = try await make(model)
        let before = await mock.recordedWrites.count
        await #expect(throws: RigError.self) { try await radio.setAGC(speed) }
        #expect(await mock.recordedWrites.count == before)
    }

    @Test(arguments: [IcomRadioModel.ic905, .ic9100], [
        [UInt8(0x16), 0x12, 0], [0x16, 0x12, 5], [0x16, 0x12],
        [0x16, 0x12, 1, 2], [0x16, 0x13, 1], [0x15, 0x12, 1], [0xFA],
    ])
    func rejectsMalformedAndUnmappedReplies(model: IcomRadioModel, payload: [UInt8]) async throws {
        let (radio, mock) = try await make(model)
        await mock.setResponse(for: request(model, [0x16, 0x12]), response: reply(model, payload))
        await #expect(throws: RigError.self) { _ = try await radio.getAGC() }
    }

    @Test(arguments: [IcomRadioModel.ic905, .ic9100])
    func rejectedWriteReleasesTransaction(model: IcomRadioModel) async throws {
        let (radio, mock) = try await make(model)
        await mock.setResponse(for: request(model, [0x16, 0x12, 1]), response: reply(model, [0xFA]))
        await #expect(throws: RigError.self) { try await radio.setAGC(.fast) }
        await mock.setResponse(for: request(model, [0x16, 0x12]), response: reply(model, [0x16, 0x12, 3]))
        #expect(try await radio.getAGC() == .slow)
    }

    @Test(arguments: [IcomRadioModel.ic905, .ic9100], [(2, UInt8(1)), (5, UInt8(2)), (3, UInt8(3))])
    func bridgeTranslatesHamlibEnumsToManufacturerBytes(model: IcomRadioModel, value: (Int, UInt8)) async throws {
        let definition = model == .ic9100 ? RadioDefinition.Icom.ic9100() : RadioDefinition.Icom.ic905()
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        let parser = RigctldCommandParser()
        await mock.setResponse(for: request(model, [0x16, 0x12, value.1]), response: reply(model, [0xFB]))
        let set = await handler.handle(try parser.parse("L AGC \(value.0)"))
        #expect(set.formatDefault() == "RPRT 0\n")
        #expect(await mock.recordedWrites.last == request(model, [0x16, 0x12, value.1]))
        await mock.setResponse(for: request(model, [0x16, 0x12]), response: reply(model, [0x16, 0x12, value.1]))
        let get = await handler.handle(try parser.parse("l AGC"))
        #expect(get.data == [String(value.0)])
        await rig.disconnect()
    }
}
