import Foundation
import Testing
@testable import RigControl

/// rigctld `X` on radios where Hamlib `ba5c3640c` takes the assisted
/// `rig_set_split_mode` path (`rig.c:5949-6023`). Expected set frames are
/// rigctl's against simts590 and simft991 (2026-12-27).
@Suite struct RigctldAssistedSplitModeTests {

    private static func ascii(_ text: String) -> Data { Data(text.utf8) }

    private func handler(_ radio: RadioDefinition, replies: [String: String])
        async throws -> (RigctldCommandHandler, MockSerialTransport)
    {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        for (query, reply) in replies {
            await mock.setResponse(for: Self.ascii(query), response: Self.ascii(reply))
        }
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    private func sent(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
    }

    /// TS-590SG: split on, then split off, `FR1;`, the mode, `FR0;`, split on.
    /// Hamlib: `FR0;FT1;`, `FR0;FT0;`, `FR1;`, `SF1...2;`, `SH00;`, `FR0;`,
    /// `FR0;FT1;` (the mode write as `M`'s). No `IF;` read; split ends on.
    @Test func ts590SGTurnsSplitOffAroundTheMode() async throws {
        let (handler, mock) = try await handler(.Kenwood.ts590SG, replies: ["ID;": "ID023;"])
        #expect(await handler.handle(.setSplitMode(mode: "USB", passband: nil)).returnCode == .ok)
        #expect(await sent(mock) == ["FR0;", "FT1;", "FR0;", "FT0;", "FR1;", "MD2;", "DA0;", "FR0;", "FR0;", "FT1;"])
        // With split already cached on, the same without the first split on.
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID023;"))
        #expect(await handler.handle(.setSplitMode(mode: "CW", passband: nil)).returnCode == .ok)
        #expect(await sent(mock) == ["FR0;", "FT0;", "FR1;", "MD3;", "FR0;", "FR0;", "FT1;"])
    }

    /// FT-991A: split on, split off, `ft991_set_split_mode`'s reads, `MD02;`,
    /// `AB;MD0C;FB014074500;`, split on; was `RPRT -11`.
    @Test func ft991ACopiesVFOAToB() async throws {
        let replies = ["ID;": "ID0670;", "FT;": "FT0;", "IF;": "IF059014200000+000000700000;",
                       "MD0;": "MD0C;", "FB;": "FB014074500;"]
        let (handler, mock) = try await handler(.Yaesu.ft991A, replies: replies)
        #expect(await handler.handle(.setSplitMode(mode: "USB", passband: nil)).returnCode == .ok)
        #expect(await sent(mock) == ["FT3;", "FT2;", "FT;", "IF;", "MD0;", "FB;", "MD02;",
                                     "AB;MD0C;FB014074500;", "FT3;"])
    }

    /// TX on VFO B (`FT1`) or memory mode: `FT3;` before the copy, as
    /// `ft991_set_split_mode` does when `ft991_get_tx_split` reads split on.
    @Test func ft991SelectsTXVFOBWhenSplitReadsOn() async throws {
        let replies = ["ID;": "ID0670;", "FT;": "FT1;", "IF;": "IF059014200000+000000700000;",
                       "MD0;": "MD02;", "FB;": "FB007074000;"]
        let mock = MockTransport()
        let proto = try #require(RadioDefinition.Yaesu.ft991.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await proto.connect()
        await mock.reset()
        for (query, reply) in replies { await mock.setResponse(for: Self.ascii(query), response: Self.ascii(reply)) }
        try await proto.setSplitMode(.cw)
        let writes = await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
        #expect(writes == ["FT;", "IF;", "FT3;", "MD0;", "FB;", "MD03;", "AB;MD02;FB007074000;"])
    }
}
