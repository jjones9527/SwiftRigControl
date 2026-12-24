import Foundation
import Testing
@testable import RigControl

/// rigctld `U NR` switches noise reduction and leaves the stored level alone,
/// as Hamlib `RIG_FUNC_NR` does (owner decision 2026-12-07). Through v1.4.1
/// the bridge also wrote a mid level (`RL008;`, `14 06 01 28`) when NR was off.
@Suite struct RigctldNoiseReductionSwitchTests {

    private func make(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connectAnsweringK2()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    private func textWrites(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
    }

    /// Text radios: the frames Hamlib's `rigctl` sends for `U NR 1` / `U NR 0`
    /// (newcat `NR0n`, `newcat.c:6290-6330`; `kenwood_set_func` `NRn`,
    /// `kenwood.c:5035-5048`; K3 through `k3.c:3095`). No `RL` write.
    @Test(arguments: [
        (RadioDefinition.Yaesu.ft710, "NR01;", "NR00;"),
        (.Yaesu.ftdx101D, "NR01;", "NR00;"),
        (.Kenwood.ts590SG, "NR1;", "NR0;"),
        (.Elecraft.k3, "NR1;", "NR0;"),
    ])
    func textRadiosSendOnlyTheSwitch(radio: RadioDefinition, on: String, off: String) async throws {
        let (handler, mock) = try await make(radio)
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0800;".utf8))

        #expect(await handler.handle(.setFunc(name: "NR", enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.setFunc(name: "NR", enabled: false)).returnCode == .ok)
        #expect(await textWrites(mock) == [on, off])
    }

    /// Icom: `16 40 0n` only (`icom_set_func`); the `14 06` level is not written.
    @Test func icomSendsOnlyTheFunctionSwitch() async throws {
        let (handler, mock) = try await make(.Icom.ic7300())
        let address: UInt8 = 0x94
        func frame(_ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
        let ack = Data([0xFE, 0xFE, 0xE0, address, 0xFB, 0xFD])
        await mock.setResponse(for: frame([0x16, 0x40, 0x01]), response: ack)
        await mock.setResponse(for: frame([0x16, 0x40, 0x00]), response: ack)

        #expect(await handler.handle(.setFunc(name: "NR", enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.setFunc(name: "NR", enabled: false)).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame([0x16, 0x40, 0x01]), frame([0x16, 0x40, 0x00])])
    }

    /// The K4's `NRmmn` carries the level with the switch, so the bridge reads
    /// the stored level and writes it back unchanged. Documented exception:
    /// Hamlib sends a bare `NR1;`, which the K4 manual does not list.
    @Test func k4KeepsTheStoredLevel() async throws {
        let (handler, mock) = try await make(.Elecraft.k4)
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID017;".utf8))
        await mock.setResponse(for: Data("NR;".utf8), response: Data("NR070;".utf8))

        #expect(await handler.handle(.setFunc(name: "NR", enabled: true)).returnCode == .ok)
        #expect(await textWrites(mock) == ["NR;", "NR071;"])
    }

    /// The Eagle's NR is a level only (0 is off), and Hamlib has no NR function
    /// for it (`TT599_FUNCS`). Documented exception: switching on from 0
    /// still writes a mid level.
    @Test func eagleStillWritesALevelFromOff() async throws {
        let (handler, mock) = try await make(.TenTec.eagle)
        await mock.setResponse(for: Data("?RMNN\r".utf8), response: Data("@RMNN0\r".utf8))

        #expect(await handler.handle(.setFunc(name: "NR", enabled: true)).returnCode == .ok)
        let writes = await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
        #expect(writes.first == "?RMNN\r")
        #expect(writes.count == 2)
        #expect(writes.last?.hasPrefix("*RMNN") == true)
    }
}
