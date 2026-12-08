import Foundation
import Testing
@testable import RigControl

/// Icom function reads take only the command echoed back with one status
/// byte (Hamlib `icom_get_func`, `icom.c:7738`). Through v1.4.1 a bare ACK
/// read as "on".
@Suite struct IcomFunctionReplyTests {

    private func make() async throws -> (IcomCIVProtocol, MockTransport, UInt8) {
        let mock = MockTransport()
        let proto = try #require(RadioDefinition.Icom.ic7300().createProtocol(transport: mock) as? IcomCIVProtocol)
        try await proto.connect()
        await mock.reset()
        return (proto, mock, await proto.civAddress)
    }

    private func query(_ address: UInt8) -> Data {
        Data([0xFE, 0xFE, address, 0xE0, 0x16, 0x46, 0xFD])
    }

    private func reply(_ body: [UInt8], _ address: UInt8) -> Data {
        Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD])
    }

    @Test func readsTheStatusByte() async throws {
        let (proto, mock, address) = try await make()
        await mock.setResponse(for: query(address), response: reply([0x16, 0x46, 0x01], address))
        let enabled = try await proto.getFunction(.vox)
        #expect(enabled)
    }

    @Test(arguments: [[0xFB], [0xFA], [0x16, 0x44, 0x01], [0x16, 0x46], [0x16, 0x46, 0x01, 0x00]] as [[UInt8]])
    func anyOtherReplyThrows(body: [UInt8]) async throws {
        let (proto, mock, address) = try await make()
        await mock.setResponse(for: query(address), response: reply(body, address))
        await #expect(throws: RigError.self) { try await proto.getFunction(.vox) }
    }
}
