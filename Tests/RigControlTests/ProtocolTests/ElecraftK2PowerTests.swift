import Foundation
import Testing
@testable import RigControl

/// K2 RF power, in watts (`PCnnn;`, KIO2 Pgmrs Ref rev E). Mock-tested only.
@Suite struct ElecraftK2PowerTests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    private func connect() async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: .Elecraft.k2, connection: .mock)
        try await rig.connectAnsweringK2()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (rig, mock)
    }

    private func powerWrites(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0.hasPrefix("PC") }
    }

    /// `L RFPOWER f` sends `PC` with `(int)(f × 15)`: 0.05 is 0.75 W, sent
    /// as `PC000;`. Hamlib does the same: kenwood_set_level truncates
    /// `val.f * power_max` into an int and clamps it to the radio's min / max
    /// (`rigs/kenwood/kenwood.c:4056-4062` at ba5c3640c; k2.c:240 uses it).
    /// Measured with that build's `rigctl -m 2021` against a pty K2 that
    /// reports 0 ... 15 W: `L RFPOWER 0.05` wrote `PC000;`, 0.5 wrote
    /// `PC007;`. Below 0.05 is refused before sending, as check_level_param
    /// refuses it (`rigs/kenwood/level_gran_elecraft.h:28`).
    ///
    /// Not copied: before its first set (and after a mode change) Hamlib
    /// reads the mode and probes the range with
    /// `PC;PC000;PC;PC255;PC;PC000;` (`kenwood.c:3786`), briefly asking the
    /// radio for 0 W and full power. The bridge uses the model's 15 W.
    @Test func bridgeTruncatesTheFractionOfFifteenWatts() async throws {
        let (rig, mock) = try await connect()
        let handler = RigctldCommandHandler(rigController: rig)
        for (value, sent) in [("0.05", "PC000;"), ("0.1", "PC001;"), ("0.5", "PC007;"), ("1", "PC015;")] {
            #expect(await handler.handle(.setLevel(name: "RFPOWER", value: value)).returnCode == .ok, "\(value)")
            #expect(await powerWrites(mock).last == sent, "\(value)")
        }
        let before = await mock.recordedWrites.count
        #expect(await handler.handle(.setLevel(name: "RFPOWER", value: "0.04")).returnCode == .invalidParam)
        #expect(await mock.recordedWrites.count == before)
    }

    /// A direct protocol call is clamped to 0 ... 15 W, as the K3 family's
    /// and Hamlib's set paths clamp (kenwood.c:4058-4060 at ba5c3640c).
    /// Through v1.6.0 `setPower(-5)` wrote `PC-05;`. In range, the bytes are
    /// the hardware-verified ones.
    @Test(arguments: [(-5, "PC000;"), (0, "PC000;"), (5, "PC005;"), (15, "PC015;"), (16, "PC015;"), (200, "PC015;")])
    func directSetPowerIsClamped(_ watts: Int, _ sent: String) async throws {
        let (rig, mock) = try await connect()
        let proto = try #require(await rig.rawProtocol as? ElecraftProtocol)
        try await proto.setPower(watts)
        #expect(await powerWrites(mock) == [sent])
    }
}
