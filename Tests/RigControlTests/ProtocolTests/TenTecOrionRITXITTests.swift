import Foundation
import Testing
@testable import RigControl

/// Orion / Orion II RIT and XIT, ported from Hamlib `8fbfedd`
/// orion.c:955-1060. The set frames are the ones `rigctl` wrote for the
/// same command in the refused-row audit. Mock-tested only.
@Suite struct TenTecOrionRITXITTests {

    private static func cr(_ text: String) -> Data { Data((text + "\r").utf8) }

    private func make(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? TenTecOrionProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    @Test(arguments: [RadioDefinition.TenTec.orion, .TenTec.orionII])
    func ritAndXITMatchRigctl(radio: RadioDefinition) async throws {
        let (handler, mock) = try await make(radio)
        #expect(await handler.handle(.setRIT(hz: 100)).returnCode == .ok)
        #expect(await handler.handle(.setXIT(hz: 100)).returnCode == .ok)
        #expect(await handler.handle(.setRIT(hz: -250)).returnCode == .ok)
        #expect(await handler.handle(.setXIT(hz: 0)).returnCode == .ok)
        #expect(await mock.recordedWrites == [Self.cr("*RMR100"), Self.cr("*RMX100"), Self.cr("*RMR-250"), Self.cr("*RMX0")])

        await mock.reset()
        await mock.setResponse(for: Self.cr("?RMR"), response: Self.cr("@RMR-250"))
        await mock.setResponse(for: Self.cr("?RMX"), response: Self.cr("@RMX0"))
        #expect(await handler.handle(.getRIT).data.first == "-250")
        #expect(await handler.handle(.getXIT).data.first == "0")
        #expect(await mock.recordedWrites == [Self.cr("?RMR"), Self.cr("?RMX")])

        #expect(await handler.handle(.setRIT(hz: 8001)).returnCode != .ok)
    }

    @Test func aMalformedReplyIsRejected() async throws {
        let (handler, mock) = try await make(.TenTec.orion)
        await mock.setResponse(for: Self.cr("?RMR"), response: Self.cr("@RMX100"))
        #expect(await handler.handle(.getRIT).returnCode != .ok)
    }

    /// tt599_caps has no set_rit/set_xit (max_rit 0).
    @Test func theEagleHasNoClarifier() async throws {
        let (handler, mock) = try await make(.TenTec.eagle)
        #expect(await handler.handle(.setRIT(hz: 100)).returnCode != .ok)
        #expect(await handler.handle(.getXIT).returnCode != .ok)
        #expect(await mock.recordedWrites.isEmpty)
    }
}
