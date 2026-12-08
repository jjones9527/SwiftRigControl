import Foundation
import Testing
@testable import RigControl

/// The IC-910H's simple band scope is `1A 08`, not the `27 10` of later
/// radios (Hamlib `ic910.c:137-170`).
@Suite struct IcomIC910ScopeTests {

    private func make() async throws -> (IcomCIVProtocol, MockTransport) {
        let mock = MockTransport()
        let proto = try #require(
            RadioDefinition.Icom.ic910H().createProtocol(transport: mock) as? IcomCIVProtocol
        )
        try await proto.connect()
        await mock.reset()
        return (proto, mock)
    }

    private func frame(_ body: [UInt8], fromRadio: Bool, address: UInt8) -> Data {
        let header: [UInt8] = fromRadio ? [0xFE, 0xFE, 0xE0, address] : [0xFE, 0xFE, address, 0xE0]
        return Data(header + body + [0xFD])
    }

    @Test func writesTheBandScopeSubcommand() async throws {
        let (proto, mock) = try await make()
        let address = await proto.civAddress
        let on = frame([0x1A, 0x08, 0x01], fromRadio: false, address: address)
        await mock.setResponse(for: on, response: frame([0xFB], fromRadio: true, address: address))
        try await proto.setFunction(.scope, enabled: true)
        #expect(await mock.recordedWrites == [on])
    }

    @Test func readsTheBandScopeState() async throws {
        let (proto, mock) = try await make()
        let address = await proto.civAddress
        let query = frame([0x1A, 0x08], fromRadio: false, address: address)
        await mock.setResponse(for: query, response: frame([0x1A, 0x08, 0x01], fromRadio: true, address: address))
        let enabled = try await proto.getFunction(.scope)
        #expect(enabled)
    }

    @Test func aReplyForAnotherSettingThrows() async throws {
        let (proto, mock) = try await make()
        let address = await proto.civAddress
        let query = frame([0x1A, 0x08], fromRadio: false, address: address)
        await mock.setResponse(for: query, response: frame([0x1A, 0x07, 0x01], fromRadio: true, address: address))
        await #expect(throws: RigError.self) { try await proto.getFunction(.scope) }
    }
}
