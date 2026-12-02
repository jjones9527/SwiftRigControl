import Foundation
import Testing
@testable import RigControl

/// Golden bytes from the individual manufacturer command tables, not the
/// generic Hamlib AGC enum values or the production translation table.
@Suite struct IcomLegacyAGCTests {
    private static let models: [IcomRadioModel] = [.ic703, .ic706mkiig, .icr75, .icr9500]

    private func definition(_ model: IcomRadioModel) -> RadioDefinition {
        switch model {
        case .ic703: .Icom.ic703()
        case .ic706mkiig: .Icom.ic706MKIIG()
        case .icr75: .Icom.icR75()
        default: .Icom.icR9500()
        }
    }

    private func expected(_ model: IcomRadioModel) -> [(AGCSpeed, UInt8, Int)] {
        switch model {
        case .ic703, .ic706mkiig: [(.fast, 1, 2), (.slow, 2, 3)]
        case .icr75: [(.off, 0, 0), (.superfast, 1, 1), (.fast, 2, 2), (.slow, 3, 3)]
        default: [(.off, 0, 0), (.fast, 1, 2), (.medium, 2, 5), (.slow, 3, 3)]
        }
    }

    private func request(_ model: IcomRadioModel, _ payload: [UInt8]) -> Data {
        Data([0xFE, 0xFE, model.defaultCIVAddress, 0xE0] + payload + [0xFD])
    }

    private func reply(_ model: IcomRadioModel, _ payload: [UInt8]) -> Data {
        Data([0xFE, 0xFE, 0xE0, model.defaultCIVAddress] + payload + [0xFD])
    }

    private func make(_ model: IcomRadioModel) async throws -> (IcomCIVProtocol, MockTransport) {
        let mock = MockTransport()
        let radio = try #require(definition(model).createProtocol(transport: mock) as? IcomCIVProtocol)
        try await radio.connect()
        return (radio, mock)
    }

    @Test(arguments: models)
    func readsAndWritesManufacturerBytes(model: IcomRadioModel) async throws {
        let (radio, mock) = try await make(model)
        for (speed, code, _) in expected(model) {
            try await radio.setAGC(speed)
            #expect(await mock.recordedWrites.last == request(model, [0x16, 0x12, code]))
            await mock.setResponse(for: request(model, [0x16, 0x12]),
                                   response: reply(model, [0x16, 0x12, code]))
            #expect(try await radio.getAGC() == speed)
        }
    }

    @Test(arguments: models)
    func unsupportedSpeedsDoNotWrite(model: IcomRadioModel) async throws {
        let (radio, mock) = try await make(model)
        let available = Set(expected(model).map { $0.0 })
        for speed in AGCSpeed.allCases where !available.contains(speed) {
            let before = await mock.recordedWrites.count
            await #expect(throws: RigError.self) { try await radio.setAGC(speed) }
            #expect(await mock.recordedWrites.count == before)
        }
        let validCodes = Set(expected(model).map { $0.1 })
        for code: UInt8 in 0...6 where !validCodes.contains(code) {
            await mock.setResponse(for: request(model, [0x16, 0x12]),
                                   response: reply(model, [0x16, 0x12, code]))
            await #expect(throws: RigError.self) { _ = try await radio.getAGC() }
        }
    }

    @Test(arguments: models, [[UInt8(0x16), 0x12, 0xFF], [0x16, 0x12],
                             [0x16, 0x12, 2, 3], [0x16, 0x13, 2], [0xFA]])
    func malformedReadReleasesTransaction(model: IcomRadioModel, payload: [UInt8]) async throws {
        let (radio, mock) = try await make(model)
        await mock.setResponse(for: request(model, [0x16, 0x12]), response: reply(model, payload))
        await #expect(throws: RigError.self) { _ = try await radio.getAGC() }
        let valid = try #require(expected(model).last)
        await mock.setResponse(for: request(model, [0x16, 0x12]), response: reply(model, [0x16, 0x12, valid.1]))
        #expect(try await radio.getAGC() == valid.0)
    }

    @Test func r75SuperfastReadIsNotMislabeledAsFast() async throws {
        let (radio, mock) = try await make(.icr75)
        await mock.setResponse(for: request(.icr75, [0x16, 0x12]), response: reply(.icr75, [0x16, 0x12, 1]))
        #expect(try await radio.getAGC() == .superfast)
    }

    @Test(arguments: models)
    func bridgeEnumsStayDistinctFromWireBytes(model: IcomRadioModel) async throws {
        let rig = try RigController(radio: definition(model), connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        let parser = RigctldCommandParser()
        for (_, code, hamlibValue) in expected(model) {
            await mock.setResponse(for: request(model, [0x16, 0x12, code]), response: reply(model, [0xFB]))
            let set = await handler.handle(try parser.parse("L AGC \(hamlibValue)"))
            #expect(set.formatDefault() == "RPRT 0\n")
            #expect(await mock.recordedWrites.last == request(model, [0x16, 0x12, code]))
            await mock.setResponse(for: request(model, [0x16, 0x12]), response: reply(model, [0x16, 0x12, code]))
            let get = await handler.handle(try parser.parse("l AGC"))
            #expect(get.data == [String(hamlibValue)])
        }
        for value in ["1", "SUPERFAST"] {
            let before = await mock.recordedWrites.count
            let response = await handler.handle(try parser.parse("L AGC \(value)"))
            if model == .icr75 {
                #expect(response.formatDefault() == "RPRT 0\n")
                #expect(await mock.recordedWrites.last == request(model, [0x16, 0x12, 1]))
            } else {
                #expect(response.formatDefault() != "RPRT 0\n")
                #expect(await mock.recordedWrites.count == before)
            }
        }
        await rig.disconnect()
    }
}
