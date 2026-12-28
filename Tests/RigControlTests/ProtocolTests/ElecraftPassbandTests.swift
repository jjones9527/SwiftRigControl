import Foundation
import Testing
@testable import RigControl

/// rigctld `m` on the Elecraft radios prints the radio's filter width, as
/// Hamlib's `k2_get_mode` / `k3_get_mode` do (Hamlib master ba5c3640c,
/// `rigs/kenwood/k2.c:429-482`, `rigs/kenwood/k3.c:1051-1173`).
///
/// The K2 wire was captured from the reference `rigctl -m 2021` against a
/// KIO2 fake at K20 with SSB FL2 = 1600 Hz: `MD;` `MD2;`, `K22;`, `FW;`
/// `FW160020;`, `K20;` `ID;`, printing `USB` / `1600`. The real K2 on the
/// 2026-12-27 bench printed the same through Hamlib 4.7.2, and `USB` /
/// `2400` (a nominal width) through the bridge. The K3 / KX3 rows are the
/// `HAMLIB_DIFF_AUDIT_ROWS_2026-12-27.json` `m` rows Hamlib answered.
@Suite struct ElecraftPassbandTests {

    private static func ascii(_ text: String) -> Data { Data(text.utf8) }

    private func make(_ radio: RadioDefinition, replies: [String: String])
        async throws -> (RigController, RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connectAnsweringK2()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        for (command, reply) in replies {
            await mock.setResponse(for: Self.ascii(command), response: Self.ascii(reply))
        }
        return (rig, RigctldCommandHandler(rigController: rig), mock)
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: - K2

    /// Hamlib's bytes, less the `ID;` after `K20;`: K2 sets stay plain
    /// writes until the ROADMAP 5.8.1 hardware re-check.
    @Test func k2ModeReadsTheExtendedFilterWidth() async throws {
        let (_, handler, mock) = try await make(.Elecraft.k2, replies: ["MD;": "MD2;", "FW;": "FW160020;"])

        let response = await handler.handle(.getMode)

        #expect(response.formatDefault() == "USB\n1600\n")
        #expect(await writes(mock) == ["MD;", "K22;", "FW;", "K20;"])
    }

    @Test(arguments: [
        ("MD3;", "FW040030;", "CW\n400\n"),
        ("MD7;", "FW020041;", "CWR\n200\n"),
        ("MD1;", "FW250010;", "LSB\n2500\n"),
        ("MD9;", "FW070032;", "PKTUSB\n700\n"),
    ])
    func k2ModeReportsEachFilter(mode: String, fw: String, expected: String) async throws {
        let (_, handler, _) = try await make(.Elecraft.k2, replies: ["MD;": mode, "FW;": fw])
        #expect(await handler.handle(.getMode).formatDefault() == expected)
    }

    /// A basic-form `FW` reply (the radio didn't take `K22`) fails `m`, as
    /// Hamlib's eight-character check does (`k2.c:458`), and `K20;` still
    /// goes out so the radio isn't left in K22.
    @Test func k2BasicFormReplyFailsAndStillRestoresK20() async throws {
        let (_, handler, mock) = try await make(.Elecraft.k2, replies: ["MD;": "MD2;", "FW;": "FW0000;"])

        let response = await handler.handle(.getMode)

        #expect(response.returnCode != .ok)
        #expect(await writes(mock) == ["MD;", "K22;", "FW;", "K20;"])
    }

    /// `\get_vfo_info` prints the same width (it goes through `get_mode`).
    @Test func k2VFOInfoPrintsTheFilterWidth() async throws {
        let (_, handler, _) = try await make(.Elecraft.k2, replies: [
            "FA;": "FA00014074000;", "MD;": "MD2;", "FW;": "FW160020;",
        ])
        let response = await handler.handle(.getVFOInfo(vfo: "VFOA"))
        #expect(response.data.prefix(3) == ["14074000", "USB", "1600"])
    }

    /// `getIFFilter` reads the same extended width: FL2 at 1600 Hz was
    /// `.filter3` from the basic `FW0000;` before.
    @Test func k2IFFilterReadsTheExtendedWidth() async throws {
        let (rig, _, mock) = try await make(.Elecraft.k2, replies: ["FW;": "FW160020;"])

        #expect(try await rig.ifFilter() == .filter2)
        #expect(await writes(mock) == ["K22;", "FW;", "K20;"])
    }

    /// `getIFFilter` returns the filter number, not a width bucket, so a
    /// narrow FL2 still reads back as `.filter2`; FL4 reads as `.filter3`.
    @Test(arguments: [
        ("FW240010;", IFFilter.filter1), ("FW040020;", .filter2),
        ("FW200030;", .filter3), ("FW020042;", .filter3),
    ])
    func k2IFFilterReadsTheFilterNumber(reply: String, expected: IFFilter) async throws {
        let (rig, _, _) = try await make(.Elecraft.k2, replies: ["FW;": reply])
        #expect(try await rig.ifFilter() == expected)
    }

    /// `setIFFilter` selects FLn with the extended `FW0000n;` between
    /// `K22;` and `K20;`, as `k2_set_mode` does (`k2.c:391-415`); the basic
    /// `FWxxxx;` it sent before steps to the next filter (KIO2 rev E, "FW").
    @Test(arguments: [(IFFilter.filter1, "FW00001;"), (.filter2, "FW00002;"), (.filter3, "FW00003;")])
    func k2SetIFFilterSelectsTheFilterNumber(filter: IFFilter, command: String) async throws {
        let (rig, _, mock) = try await make(.Elecraft.k2, replies: [:])

        try await rig.setIFFilter(filter)

        #expect(await writes(mock) == ["K22;", command, "K20;"])
    }

    // MARK: - K3 family

    @Test(arguments: [
        ([("MD;", "MD2;"), ("BW;", "BW0270;")], "USB\n2700\n", ["MD;", "BW;"]),
        ([("MD;", "MD3;"), ("BW;", "BW0100;")], "CW\n1000\n", ["MD;", "BW;"]),
        ([("MD;", "MD4;"), ("BW;", "BW1300;")], "FM\n13000\n", ["MD;", "BW;"]),
        ([("MD;", "MD6;"), ("DT;", "DT2;"), ("BW;", "BW0200;")], "RTTY\n2000\n", ["MD;", "DT;", "BW;"]),
        ([("MD;", "MD9;"), ("DT;", "DT0;"), ("BW;", "BW0200;")], "PKTLSB\n2000\n", ["MD;", "DT;", "BW;"]),
    ])
    func k3ModeReadsBW(replies: [(String, String)], expected: String, wire: [String]) async throws {
        for radio in [RadioDefinition.Elecraft.k3, .Elecraft.kx3] {
            let table = Dictionary(uniqueKeysWithValues: replies)
            let (_, handler, mock) = try await make(radio, replies: table)
            #expect(await handler.handle(.getMode).formatDefault() == expected)
            #expect(await writes(mock) == wire)
        }
    }

    /// VFO B reads `BW$` on the K3, K3S and K4, `BW` on the KX2 / KX3
    /// (`k3.c:1066-1076`).
    @Test(arguments: [
        (RadioDefinition.Elecraft.k3, "BW$;", "BW$0240;"),
        (.Elecraft.k3S, "BW$;", "BW$0240;"),
        (.Elecraft.k4, "BW$;", "BW$0240;"),
        (.Elecraft.kx3, "BW;", "BW0240;"),
        (.Elecraft.kx2, "BW;", "BW0240;"),
    ])
    func vfoBPassbandQuery(radio: RadioDefinition, query: String, reply: String) async throws {
        let (rig, _, mock) = try await make(radio, replies: [query: reply])
        let elecraft = try #require(await rig.rawProtocol as? ElecraftProtocol)

        #expect(try await elecraft.readPassband(vfo: .b) == 2400)
        #expect(await writes(mock) == [query])
    }

    @Test func malformedBWReplyIsRejected() async throws {
        let (rig, _, _) = try await make(.Elecraft.k3, replies: ["BW;": "BW27;"])
        let elecraft = try #require(await rig.rawProtocol as? ElecraftProtocol)
        await #expect(throws: RigError.self) { try await elecraft.readPassband(vfo: .a) }
    }
}
