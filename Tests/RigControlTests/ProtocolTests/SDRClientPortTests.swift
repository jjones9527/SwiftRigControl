import Foundation
import Testing
@testable import RigControl

/// PowerSDR / Thetis `MUTE` and `SQL`, SDR-Console `RFPOWER` and
/// `BKIN_DLYMS`, ported from Hamlib `8fbfedd` flex6xxx.c and kenwood.c.
/// The expected frames are the ones `rigctl` wrote in the refused-row audit,
/// except where noted. Mock-tested only.
@Suite struct SDRClientPortTests {

    private func make(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? KenwoodProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        // Set commands are confirmed with `ID;`, as elsewhere on Kenwood.
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID019;".utf8))
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    /// `U MUTE 1` → `ZZMA1;`, `U SQL 1` → `ZZSO1;` (powersdr_set_func).
    @Test(arguments: [RadioDefinition.Flex.powerSDR, .Flex.thetis])
    func muteAndSquelchMatchRigctl(radio: RadioDefinition) async throws {
        let (handler, mock) = try await make(radio)
        #expect(await handler.handle(.setFunc(name: "MUTE", enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.setFunc(name: "SQL", enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.setFunc(name: "SQL", enabled: false)).returnCode == .ok)
        #expect(await writes(mock).filter { $0.hasPrefix("ZZ") } == ["ZZMA1;", "ZZSO1;", "ZZSO0;"])

        await mock.setResponse(for: Data("ZZMA;".utf8), response: Data("ZZMA1;".utf8))
        await mock.setResponse(for: Data("ZZSO;".utf8), response: Data("ZZSO0;".utf8))
        #expect(await handler.handle(.getFunc(name: "MUTE")).data.first == "1")
        #expect(await handler.handle(.getFunc(name: "SQL")).data.first == "0")
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.set & (1 << 17) != 0 && masks.set & (1 << 20) != 0 && masks.get & (1 << 20) != 0)
    }

    /// SQL is PowerSDR / Thetis only.
    @Test func squelchSwitchIsRefusedElsewhere() async throws {
        let (handler, mock) = try await make(.Kenwood.ts2000)
        #expect(await handler.handle(.setFunc(name: "SQL", enabled: true)).returnCode != .ok)
        #expect(await writes(mock).allSatisfy { !$0.hasPrefix("ZZSO") })
    }

    /// `L BKIN_DLYMS 500` → `SD0500;`, as rigctl.
    @Test func sdrConsoleBreakInDelay() async throws {
        let (handler, mock) = try await make(.Flex.sdrConsole)
        #expect(await handler.handle(.setLevel(name: "BKIN_DLYMS", value: "500")).returnCode == .ok)
        #expect(await writes(mock).first == "SD0500;")
    }

    /// `L RFPOWER 0.5` → `PC050;`. rigctl wrote `PC000;`: its first RFPOWER
    /// write skips the power-range query and scales by an unset maximum of 0
    /// (kenwood.c:4041-4057), so we deliberately differ.
    @Test func sdrConsoleRFPower() async throws {
        let (handler, mock) = try await make(.Flex.sdrConsole)
        #expect(await handler.handle(.setLevel(name: "RFPOWER", value: "0.5")).returnCode == .ok)
        #expect(await writes(mock).first == "PC050;")
    }
}
