import Foundation
import Testing
@testable import RigControl

/// The five single refused rows, ported from Hamlib `8fbfedd`: FT-100 split
/// (ft100.c), FT-891 split mode (ft891.c), FT-920 TUNER (ft920.c), FTX-1
/// DUAL_WATCH (ftx1_vfo.c) and the Eagle RF read (orion.c). Mock-tested only.
@Suite struct SingleRowPortTests {

    private func make(_ base: RadioDefinition, replies: [Data: Data] = [:]) async throws -> (RigctldCommandHandler, MockTransport) {
        let mock = MockTransport()
        let proto = base.createProtocol(transport: mock)
        let definition = RadioDefinition(manufacturer: base.manufacturer, model: base.model, defaultBaudRate: base.defaultBaudRate,
                                         capabilities: base.capabilities, protocolFactory: { _ in proto })
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connect()
        await mock.reset()
        for (query, reply) in replies { await mock.setResponse(for: query, response: reply) }
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    /// `S 1 VFOB` → `00 00 00 01 01` (the backend frame; rigctl's frontend
    /// also selected VFO B and read status first). `s` reads flags bit 0.
    @Test func ft100Split() async throws {
        let flags = Data([0x01, 0, 0, 0, 0, 0, 0, 0])
        let (handler, mock) = try await make(.Yaesu.ft100, replies: [Data([0, 0, 0, 1, 0xFA]): flags])
        #expect(await handler.handle(.setSplitVFO(enabled: true, txVFO: "VFOB")).returnCode == .ok)
        #expect(await handler.handle(.setSplitVFO(enabled: false, txVFO: "VFOA")).returnCode == .ok)
        #expect(await mock.recordedWrites == [Data([0, 0, 0, 1, 0x01]), Data([0, 0, 0, 0, 0x01])])
        // Within the cache window `s` repeats `S 0 VFOA`; outside it reads.
        #expect(await handler.handle(.getSplitVFO).data == ["0", "VFOA"])
        await handler.setSplitRoutingWindow(.zero)
        #expect(await handler.handle(.getSplitVFO).data.first == "1")
    }

    /// `X USB 0` turns split on (`ST1;`, rig_set_split_mode) then follows
    /// ft891_set_split_mode: read B, set A's mode, `AB;`, restore B.
    @Test func ft891SplitModeCopiesAToB() async throws {
        let (handler, mock) = try await make(.Yaesu.ft891, replies: [
            Self.ascii("FB;"): Self.ascii("FB014074000;"),
            Self.ascii("ID;"): Self.ascii("ID0650;"),
        ])
        #expect(await handler.handle(.setSplitMode(mode: "USB", passband: 0)).returnCode == .ok)
        let writes = await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
        #expect(writes == ["ST1;", "FB;", "MD02;", "AB;", "FB014074000;"])
    }

    /// `U TUNER 1` → `00 00 00 01 81`; `u TUNER` reads the status flags.
    @Test func ft920Tuner() async throws {
        let flags = Data([0, 0, 0x02, 0, 0, 0, 0, 0])
        let (handler, mock) = try await make(.Yaesu.ft920, replies: [Data([0, 0, 0, 1, 0xFA]): flags])
        #expect(await handler.handle(.setFunc(name: "TUNER", enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.setFunc(name: "TUNER", enabled: false)).returnCode == .ok)
        #expect(await mock.recordedWrites == [Data([0, 0, 0, 1, 0x81]), Data([0, 0, 0, 0, 0x81])])
        #expect(await handler.handle(.getFunc(name: "TUNER")).data.first == "1")
    }

    /// `U DUAL_WATCH 1` → `FR00;` (dual receive); off is `FR01;`.
    @Test func ftx1DualWatch() async throws {
        let (handler, mock) = try await make(.Yaesu.ftx1, replies: [
            Self.ascii("ID;"): Self.ascii("ID0840;"),
            Self.ascii("FR;"): Self.ascii("FR01;"),
        ])
        #expect(await handler.handle(.setFunc(name: "DUAL_WATCH", enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.setFunc(name: "DUAL_WATCH", enabled: false)).returnCode == .ok)
        let writes = await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0.hasPrefix("FR") }
        #expect(writes == ["FR00;", "FR01;"])
        #expect(await handler.handle(.getFunc(name: "DUAL_WATCH")).data.first == "0")
    }

    /// `l RF` → `?RMG` → `@RMG50` = 0.5; the set stays refused as in rigctl.
    @Test func eagleRFRead() async throws {
        let (handler, mock) = try await make(.TenTec.eagle, replies: [Self.ascii("?RMG\r"): Self.ascii("@RMG50\r")])
        #expect(await handler.handle(.getLevel(name: "RF")).formatDefault() == "0.500000\n")
        #expect(await mock.recordedWrites == [Self.ascii("?RMG\r")])
        #expect(await handler.handle(.setLevel(name: "RF", value: "0.5")).returnCode != .ok)
    }
}
