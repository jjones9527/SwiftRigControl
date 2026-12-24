import Foundation
import Testing
@testable import RigControl

/// RIT/XIT offset on the Elecraft K3 family (Hamlib `set_rit_xit`,
/// `k3.c:3241-3282`). The K2 has no `RO`.
@Suite struct ElecraftRITOffsetTests {

    private func make(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connectAnsweringK2()
        let proto = try #require(await rig.rawProtocol as? ElecraftProtocol)
        let mock = await proto.transport as! MockSerialTransport
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID017;".utf8))
        return (rig, mock)
    }

    private func sent(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
    }

    @Test func k3FamilyWritesTheOffset() async throws {
        for radio in [RadioDefinition.Elecraft.k3, .Elecraft.k4, .Elecraft.kx3] {
            let (rig, mock) = try await make(radio)
            try await rig.setRIT(RITXITState(enabled: true, offset: 500))
            try await rig.setXIT(RITXITState(enabled: true, offset: -300))
            try await rig.setRIT(RITXITState(enabled: true, offset: 0))
            try await rig.setRIT(.disabled)
            #expect(await sent(mock) == ["RT1;", "RO+0500;", "XT1;", "RO-0300;", "RT1;", "RC;", "RT0;", "RC;"])
        }
    }

    @Test func anOffsetTheRadioCannotHoldSendsNothing() async throws {
        let (rig, mock) = try await make(.Elecraft.k3)
        await #expect(throws: RigError.self) { try await rig.setRIT(RITXITState(enabled: true, offset: 10_000)) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// `IF` is `+yyyy` then the RIT and XIT flags (KIO2 reference); reading a
    /// sixth character turned +500 into 5001.
    @Test(arguments: [("+0500", 500), ("-0300", -300), ("+0000", 0)])
    func offsetReadStopsBeforeTheRITFlag(field: String, hertz: Int) async throws {
        let (rig, mock) = try await make(.Elecraft.k2)
        await mock.setResponse(for: Data("RT;".utf8), response: Data("RT1;".utf8))
        await mock.setResponse(for: Data("IF;".utf8),
                               response: Data("IF00014074000     \(field)10 0002000001 ;".utf8))
        #expect(try await rig.getRIT(cached: false) == RITXITState(enabled: true, offset: hertz))
    }

    @Test func k2StillSendsOnlyTheSwitch() async throws {
        let (rig, mock) = try await make(.Elecraft.k2)
        try await rig.setRIT(RITXITState(enabled: true, offset: 500))
        #expect(await sent(mock) == ["RT1;"])
    }
}
