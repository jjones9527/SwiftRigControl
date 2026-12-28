import Foundation
import Testing
@testable import RigControl

/// K3 / K3S / KX2 / KX3 rigctld RFPOWER, as Hamlib's k3_set_level and
/// k3_get_level do it at 814b01163: a fraction of `k3_get_maxpower`
/// (k3.c:2387-2439; 110 W with a KPA3/KPA100 in `OM`, the KX band limit
/// from `BN`, else 15 W), written as the K22 `PCnnnr` (k3.c:2673-2676) and
/// read back from `PCnnn` / `PCnnnr` (k3.c:3048-3075). Expected strings were
/// produced by the same C expressions compiled with cc.
@Suite struct ElecraftK3PowerTests {

    private static func ascii(_ text: String) -> Data { Data(text.utf8) }
    /// Hamlib's own `OM` fixtures (tests/testelecraft.c): with and without
    /// the `P` (KPA3) option letter.
    static let withKPA3 = "OM AP----------;"
    static let withoutKPA = "OM A-----------;"

    private func make(_ radio: RadioDefinition, om: String, band: String? = nil)
        async throws -> (RigController, RigctldCommandHandler, MockSerialTransport)
    {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connectAnsweringK2()
        let mock = await rig.rawProtocol.transport as! MockSerialTransport
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID017;"))
        await mock.setResponse(for: Self.ascii("OM;"), response: Self.ascii(om))
        if let band { await mock.setResponse(for: Self.ascii("BN;"), response: Self.ascii(band)) }
        return (rig, RigctldCommandHandler(rigController: rig), mock)
    }

    private func pcWrites(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0.hasPrefix("PC") }
    }

    @Test(arguments: [
        (withKPA3, "0.5", "PC0551;"), (withKPA3, "0.02", "PC0220;"), (withKPA3, "0", "PC0000;"),
        (withKPA3, "1", "PC1101;"), (withKPA3, "0.333", "PC0371;"),
        (withoutKPA, "0.5", "PC0750;"), (withoutKPA, "1", "PC1500;"), (withoutKPA, "0.25", "PC0380;"),
    ])
    func k3SetsPCnnnrOverItsMaximum(om: String, value: String, wire: String) async throws {
        let (_, handler, mock) = try await make(.Elecraft.k3, om: om)
        let response = await handler.handle(.setLevel(name: "RFPOWER", value: value))
        #expect(response.returnCode == .ok, "L RFPOWER \(value)")
        #expect(await pcWrites(mock) == [wire], "L RFPOWER \(value)")
    }

    /// KX2 / KX3 without a KPA100 take the band limit from `BN`.
    @Test(arguments: [("BN03;", "PC0750;"), ("BN00;", "PC0600;"), ("BN10;", "PC0500;"), ("BN16;", "PC0150;")])
    func kx3UsesTheBandLimit(band: String, wire: String) async throws {
        let (_, handler, mock) = try await make(.Elecraft.kx3, om: Self.withoutKPA, band: band)
        #expect(await handler.handle(.setLevel(name: "RFPOWER", value: "0.5")).returnCode == .ok)
        #expect(await pcWrites(mock) == [wire], "\(band)")
    }

    @Test(arguments: [
        (withKPA3, "PC0551;", "0.500000"), (withKPA3, "PC0750;", "0.068182"), (withKPA3, "PC055;", "0.500000"),
        (withKPA3, "PC0371;", "0.336364"), (withoutKPA, "PC0750;", "0.500000"),
        (withoutKPA, "PC1500;", "1.000000"), (withoutKPA, "PC0380;", "0.253333"),
    ])
    func k3ReadsPCAgainstItsMaximum(om: String, reply: String, printed: String) async throws {
        let (_, handler, mock) = try await make(.Elecraft.k3, om: om)
        await mock.setResponse(for: Self.ascii("PC;"), response: Self.ascii(reply))
        #expect(await handler.handle(.getLevel(name: "RFPOWER")).data == [printed], "\(reply)")
    }

    /// `k3_get_level` refuses a `PC` reply that isn't 5 or 6 characters
    /// with -RIG_EPROTO before reading the maximum.
    @Test func malformedReplyIsAProtocolError() async throws {
        let (_, handler, mock) = try await make(.Elecraft.k3, om: Self.withKPA3)
        await mock.setResponse(for: Self.ascii("PC;"), response: Self.ascii("PC05;"))
        #expect(await handler.handle(.getLevel(name: "RFPOWER")).returnCode == .protocolError)
        #expect(!(await mock.recordedWrites.contains(Self.ascii("OM;"))))
    }

    /// Connect saves the `K2` extension level and selects K22; disconnect
    /// puts it back before `AI` (elecraft.c:170-190, 411-431).
    @Test func connectSelectsK22AndDisconnectRestoresIt() async throws {
        let mock = MockTransport()
        let k3 = try #require(RadioDefinition.Elecraft.k3.createProtocol(transport: mock) as? ElecraftProtocol)
        await mock.setResponse(for: Self.ascii("AI;"), response: Self.ascii("AI1;"))
        await mock.setResponse(for: Self.ascii("K2;"), response: Self.ascii("K21;"))
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID017;"))
        try await k3.connect()
        await k3.disconnect()
        let writes = await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
        #expect(writes == ["AI;", "AI0;", "ID;", "K2;", "K22;", "K21;", "ID;", "AI1;", "ID;"])
    }

    /// The K2 keeps its plain `PCnnn` and doesn't switch to K22: connect
    /// saves the level with `K2;` and selects `K20;` (wave 7), never `K22;`.
    @Test func k2IsUnchanged() async throws {
        let mock = MockTransport()
        let k2 = try #require(RadioDefinition.Elecraft.k2.createProtocol(transport: mock) as? ElecraftProtocol)
        try await k2.connectAnsweringK2()
        let writes = await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
        #expect(writes.suffix(2) == ["K2;", "K20;"] && !writes.contains("K22;"))
        await mock.reset()
        try await k2.setPower(5)
        #expect(await mock.recordedWrites.first == Self.ascii("PC005;"))
    }
}
