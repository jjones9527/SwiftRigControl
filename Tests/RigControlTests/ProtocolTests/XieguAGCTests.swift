import Foundation
import Testing
@testable import RigControl

@Suite struct XieguAGCTests {
    private func definition(_ model: IcomRadioModel) -> RadioDefinition {
        model == .xieguX6200 ? .Xiegu.x6200 : .Xiegu.x6100
    }

    private func request(_ payload: [UInt8]) -> Data {
        Data([0xFE, 0xFE, 0xA4, 0xE0] + payload + [0xFD])
    }

    private func reply(_ payload: [UInt8]) -> Data {
        Data([0xFE, 0xFE, 0xE0, 0xA4] + payload + [0xFD])
    }

    private func make(_ model: IcomRadioModel) async throws -> (IcomCIVProtocol, MockTransport) {
        let mock = MockTransport()
        let radio = try #require(definition(model).createProtocol(transport: mock) as? IcomCIVProtocol)
        try await radio.connect()
        return (radio, mock)
    }

    @Test(arguments: [
        (IcomRadioModel.xieguX6200, AGCSpeed.off, UInt8(0), 0),
        (.xieguX6200, .fast, 1, 2), (.xieguX6200, .slow, 2, 3), (.xieguX6200, .auto, 3, 6),
        (.xieguX6100, .off, 0, 0), (.xieguX6100, .fast, 1, 2),
    ])
    func mappedSpeedsUseDocumentedBytes(value: (IcomRadioModel, AGCSpeed, UInt8, Int)) async throws {
        let (radio, mock) = try await make(value.0)
        try await radio.setAGC(value.1)
        #expect(await mock.recordedWrites.last == request([0x16, 0x12, value.2]))
        await mock.setResponse(for: request([0x16, 0x12]), response: reply([0x16, 0x12, value.2]))
        #expect(try await radio.getAGC() == value.1)

        let rig = try RigController(radio: definition(value.0), connection: .mock)
        try await rig.connect()
        let bridgeMock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await bridgeMock.reset()
        await bridgeMock.setResponse(for: request([0x16, 0x12, value.2]), response: reply([0xFB]))
        await bridgeMock.setResponse(for: request([0x16, 0x12]), response: reply([0x16, 0x12, value.2]))
        let handler = RigctldCommandHandler(rigController: rig)
        let parser = RigctldCommandParser()
        let set = await handler.handle(try parser.parse("L AGC \(value.3)"))
        #expect(set.formatDefault() == "RPRT 0\n")
        #expect(await bridgeMock.recordedWrites.last == request([0x16, 0x12, value.2]))
        let get = await handler.handle(try parser.parse("l AGC"))
        #expect(get.data == [String(value.3)])
        await rig.disconnect()
    }

    @Test(arguments: [AGCSpeed.medium, .superfast])
    func x6200UnsupportedSpeedsDoNotWrite(speed: AGCSpeed) async throws {
        let (radio, mock) = try await make(.xieguX6200)
        let before = await mock.recordedWrites.count
        await #expect(throws: RigError.self) { try await radio.setAGC(speed) }
        #expect(await mock.recordedWrites.count == before)
    }

    @Test(arguments: [UInt8(2), 3, 4, 5, 6])
    func x6100AmbiguousOrUnknownReadIsRejected(code: UInt8) async throws {
        let (radio, mock) = try await make(.xieguX6100)
        await mock.setResponse(for: request([0x16, 0x12]), response: reply([0x16, 0x12, code]))
        await #expect(throws: RigError.self) { _ = try await radio.getAGC() }
    }

    @Test(arguments: [IcomRadioModel.xieguX6100, .xieguX6200], [
        [UInt8(0x16), 0x12, 0xFF], [0x16, 0x12], [0x16, 0x12, 1, 2],
        [0x16, 0x13, 1], [0x15, 0x12, 1], [0xFA],
    ])
    func malformedRepliesDoNotBecomeAGCValues(model: IcomRadioModel, payload: [UInt8]) async throws {
        let (radio, mock) = try await make(model)
        await mock.setResponse(for: request([0x16, 0x12]), response: reply(payload))
        await #expect(throws: RigError.self) { _ = try await radio.getAGC() }
    }

    @Test(arguments: [IcomRadioModel.xieguX6100, .xieguX6200])
    func rejectedSetReleasesOwnership(model: IcomRadioModel) async throws {
        let (radio, mock) = try await make(model)
        await mock.setResponse(for: request([0x16, 0x12, 1]), response: reply([0xFA]))
        await #expect(throws: RigError.self) { try await radio.setAGC(.fast) }
        await mock.setResponse(for: request([0x16, 0x12]), response: reply([0x16, 0x12, 0]))
        #expect(try await radio.getAGC() == .off)
    }
}
