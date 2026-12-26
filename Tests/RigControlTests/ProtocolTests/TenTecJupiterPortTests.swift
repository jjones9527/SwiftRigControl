import Foundation
import Testing
@testable import RigControl

/// Jupiter (TT-538) PTT, split and IF, ported from Hamlib `8fbfedd`
/// jupiter.c. The set frames are the ones `rigctl` wrote for the same
/// command in the refused-row audit. Mock-tested only.
@Suite struct TenTecJupiterPortTests {

    private func make() async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: .TenTec.jupiter, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? TenTecLegacyProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    /// `T 1` → `Q1\r` (tt538_set_ptt); no reply is read.
    @Test func pttMatchesRigctl() async throws {
        let (handler, mock) = try await make()
        #expect(await handler.handle(.setPTT(enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.setPTT(enabled: false)).returnCode == .ok)
        #expect(await mock.recordedWrites == [Data("Q1\r".utf8), Data("Q0\r".utf8)])
    }

    /// `S 1 VFOB` → `*O1\r`; `s` → `?O\r`.
    @Test func splitMatchesRigctl() async throws {
        let (handler, mock) = try await make()
        #expect(await handler.handle(.setSplitVFO(enabled: true, txVFO: "VFOB")).returnCode == .ok)
        #expect(await handler.handle(.setSplitVFO(enabled: false, txVFO: "VFOA")).returnCode == .ok)
        #expect(await mock.recordedWrites == [Data("*O1\r".utf8), Data("*O0\r".utf8)])

        await mock.reset()
        await mock.setResponse(for: Data("?O\r".utf8), response: Data("O1\r".utf8))
        // Outside Hamlib's 1 s split cache, which would repeat `S 0 VFOA`.
        await handler.setSplitRoutingWindow(.zero)
        #expect(await handler.handle(.getSplitVFO).data.first == "1")
        #expect(await mock.recordedWrites == [Data("?O\r".utf8)])

        await mock.setResponse(for: Data("?O\r".utf8), response: Data("O7\r".utf8))
        #expect(await handler.handle(.getSplitVFO).returnCode != .ok)
    }

    /// `L IF 0.5` → `*P 00 00\r`: integer levels are read with `%d`, so 0.5
    /// is 0, as in rigctl.
    @Test func ifLevelParsesLikeRigctl() async throws {
        let (handler, mock) = try await make()
        #expect(await handler.handle(.setLevel(name: "IF", value: "0.5")).returnCode == .ok)
        #expect(await handler.handle(.setLevel(name: "IF", value: "-100")).returnCode == .ok)
        #expect(await handler.handle(.setLevel(name: "IF", value: "x")).returnCode != .ok)
        #expect(await mock.recordedWrites == [Data([0x2A, 0x50, 0x00, 0x00, 0x0D]), Data([0x2A, 0x50, 0xFF, 0x9C, 0x0D])])
    }
}
