import Foundation
import Testing
@testable import RigControl

/// `m` straight after `M USB 0` reads the radio; the bridge never answers it
/// from the controller's 0.5 s mode cache (`getMode` reads with
/// `cached: false`).
///
/// The `USB 0` seen on the 2026-12-24 bench (`rigctl -m 2 … M USB 0 m`) came
/// from the client: Hamlib's `rig_get_mode` answers from its own 500 ms cache
/// and the request never reaches the server. Hamlib 4.7.2's `rigctl` does the
/// same against Hamlib's own `rigctld -m 1` (prints `USB` / `0`); upstream
/// master resolves a width of 0 to `rig_passband_normal` when it caches the
/// set (`src/cache.c:451-470`, `src/rig.c:3726` at ba5c3640c), so the newer
/// client prints the first width the server's `dump_state` lists for the mode.
@Suite struct RigctldModeReadAfterSetTests {

    private static func ascii(_ s: String) -> Data { s.data(using: .ascii)! }

    @Test func modeReadAfterSetGoesToTheRadio() async throws {
        let rig = try RigController(radio: .Elecraft.k2, connection: .mock)
        try await rig.connectAnsweringK2()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Self.ascii("MD;"), response: Self.ascii("MD2;"))
        // The K2 passband is the extended `FW` width (`k2_get_mode`).
        await mock.setResponse(for: Self.ascii("FW;"), response: Self.ascii("FW160020;"))
        let handler = RigctldCommandHandler(rigController: rig)

        #expect(await handler.handle(.setMode(mode: "USB", passband: 0)).returnCode == .ok)
        let writesAfterSet = await mock.recordedWrites.count
        let read = await handler.handle(.getMode)

        #expect(await mock.recordedWrites.dropFirst(writesAfterSet).contains(Self.ascii("MD;")))
        #expect(read.formatDefault() == "USB\n1600\n")
    }
}
