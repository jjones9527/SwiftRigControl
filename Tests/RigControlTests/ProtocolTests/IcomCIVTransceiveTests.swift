import Foundation
import Testing
@testable import RigControl

/// CI-V transceive is a `1A 05` menu item whose number differs by model
/// (the `RIG_FUNC_TRANSCEIVE` rows of Hamlib's Icom `extcmds`).
@Suite struct IcomCIVTransceiveTests {

    private static let menus: [(RadioDefinition, [UInt8])] = [
        (RadioDefinition.Icom.ic705(), [0x01, 0x31]),
        (RadioDefinition.Icom.ic7300(), [0x00, 0x71]),
        (RadioDefinition.Icom.ic7300MK2(), [0x00, 0x89]),
        (RadioDefinition.Icom.ic7610(), [0x01, 0x12]),
        (RadioDefinition.Icom.ic7760(), [0x01, 0x50]),
        (RadioDefinition.Icom.ic7850(), [0x01, 0x55]),
        (RadioDefinition.Icom.ic7851(), [0x01, 0x55]),
        (RadioDefinition.Icom.ic905(), [0x01, 0x42]),
        (RadioDefinition.Icom.ic9700(), [0x01, 0x27]),
        (RadioDefinition.Icom.icR8600(), [0x00, 0x92]),
    ]

    private func make(_ radio: RadioDefinition) async throws -> (IcomCIVProtocol, MockTransport) {
        let mock = MockTransport()
        let proto = try #require(radio.createProtocol(transport: mock) as? IcomCIVProtocol)
        try await proto.connect()
        await mock.reset()
        return (proto, mock)
    }

    private func command(_ body: [UInt8], to address: UInt8) -> Data {
        Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD])
    }

    private func reply(_ body: [UInt8], from address: UInt8) -> Data {
        Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD])
    }

    @Test(arguments: menus.indices)
    func writesAndReadsTheModelMenuItem(index: Int) async throws {
        let (radio, menu) = Self.menus[index]
        #expect(radio.capabilities.supportedFunctions.contains(.civTransceive))
        let (proto, mock) = try await make(radio)
        let address = await proto.civAddress

        let set = command([0x1A, 0x05] + menu + [0x00], to: address)
        await mock.setResponse(for: set, response: reply([0xFB], from: address))
        try await proto.setFunction(.civTransceive, enabled: false)

        let query = command([0x1A, 0x05] + menu, to: address)
        await mock.setResponse(for: query, response: reply([0x1A, 0x05] + menu + [0x01], from: address))
        let enabled = try await proto.getFunction(.civTransceive)
        #expect(enabled)
        #expect(await mock.recordedWrites == [set, query])
    }

    @Test func aReplyForAnotherMenuItemThrows() async throws {
        let (proto, mock) = try await make(RadioDefinition.Icom.ic7300())
        let address = await proto.civAddress
        await mock.setResponse(for: command([0x1A, 0x05, 0x00, 0x71], to: address),
                               response: reply([0x1A, 0x05, 0x00, 0x70, 0x01], from: address))
        await #expect(throws: RigError.self) { try await proto.getFunction(.civTransceive) }
    }

    @Test func otherRadiosRefuseWithoutWriting() async throws {
        let (proto, mock) = try await make(RadioDefinition.Icom.ic7600())
        await #expect(throws: RigError.self) { try await proto.setFunction(.civTransceive, enabled: true) }
        #expect(await mock.recordedWrites.isEmpty)
    }
}
