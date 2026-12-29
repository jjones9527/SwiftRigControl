import Foundation
import Testing
@testable import RigControl

/// Receiver settings and DCD on another VFO, on Icom-family radios without
/// select routing (`requiresVFOSelection` false; IcomCIVProtocol+VFORestore).
///
/// Decided 2026-12-28 (#16): route them like frequency and mode. Hamlib
/// `ba5c3640c` switches for each on `targetable_vfo = 0`: `rig_get_dcd`
/// (`rig.c:5043-5055`), `rig_set_ts` (`rig.c:7130-7139`) and the repeater
/// calls call `prepare_vfo` / backend / `finish_vfo` (`rig.c:504-526`);
/// `tones.c` uses `rig_prepare_setting` / `rig_restore_vfo`
/// (`tones.c:129-137`). Through wave 8 an explicit `.b` with A selected was
/// refused before any I/O.
@Suite struct IcomReceiverDCDRoutingTests {

    private static let routed: [(String, RadioDefinition)] = [
        ("IC-7000", .Icom.ic7000()), ("IC-703", .Icom.ic703()), ("IC-718", .Icom.ic718()),
        ("IC-7200", .Icom.ic7200()), ("IC-735", .Icom.ic735()), ("IC-7410", .Icom.ic7410()),
        ("IC-751", .Icom.ic751()), ("IC-R6", .Icom.icR6()), ("IC-R7100", .Icom.icR7100()),
        ("IC-R75", .Icom.icR75()), ("IC-RX7", .Icom.icRX7()), ("ID-31", .Icom.id31()),
        ("ID-51", .Icom.id51()), ("ID-52", .Icom.id52()), ("ID-52 PLUS", .Icom.id52Plus()),
    ]
    static let names = routed.map(\.0)

    private func connect(_ radio: RadioDefinition) async throws
        -> (RigController, IcomCIVProtocol, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        return (rig, proto, mock, await proto.civAddress)
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD])
    }

    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD])
    }

    private static let toneBody: [UInt8] = [0x1B, 0x00, 0x00, 0x08, 0x85]

    @Test("DCD on B with A selected: select B, 15 01, select A", arguments: names)
    func dcdOnBWithASelectedRoutes(name: String) async throws {
        let radio = try #require(Self.routed.first { $0.0 == name }?.1)
        let (rig, proto, mock, address) = try await connect(radio)
        guard await proto.supportsDCD else { return }
        let selectA = try #require(await proto.vfoSelectCommand(.a))
        let selectB = try #require(await proto.vfoSelectCommand(.b))
        await mock.setResponse(for: frame(address, [0x15, 0x01]),
                               response: reply(address, [0x15, 0x01, 0x01]))

        #expect(try await rig.dcd(vfo: .b))
        #expect(await mock.recordedWrites == [
            frame(address, selectB.command + selectB.data),
            frame(address, [0x15, 0x01]),
            frame(address, selectA.command + selectA.data),
        ])
    }

    /// ID-51 (bench-verified): the common case stays one bare frame; B with
    /// A selected goes through `07 D1` / `07 D0`.
    @Test func id51ExactBytes() async throws {
        let (rig, _, mock, address) = try await connect(.Icom.id51())
        await mock.setResponse(for: frame(address, [0x15, 0x01]),
                               response: reply(address, [0x15, 0x01, 0x00]))

        #expect(try await rig.dcd(vfo: .a) == false)
        try await rig.setReceiverSetting(.ctcssTone, value: 885, vfo: .a)
        #expect(await mock.recordedWrites == [
            frame(address, [0x15, 0x01]), frame(address, Self.toneBody),
        ])

        await mock.reset()
        await mock.setResponse(for: frame(address, [0x15, 0x01]),
                               response: reply(address, [0x15, 0x01, 0x00]))
        #expect(try await rig.dcd(vfo: .b) == false)
        try await rig.setReceiverSetting(.ctcssTone, value: 885, vfo: .b)
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0xD1]), frame(address, [0x15, 0x01]), frame(address, [0x07, 0xD0]),
            frame(address, [0x07, 0xD1]), frame(address, Self.toneBody), frame(address, [0x07, 0xD0]),
        ])
    }

    @Test func receiverSettingReadOnBWithASelected() async throws {
        let (rig, _, mock, address) = try await connect(.Icom.id51())
        await mock.setResponse(for: frame(address, [0x1B, 0x00]),
                               response: reply(address, Self.toneBody))

        #expect(try await rig.receiverSetting(.ctcssTone, vfo: .b) == 885)
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0xD1]), frame(address, [0x1B, 0x00]), frame(address, [0x07, 0xD0]),
        ])
    }

    @Test func receiverSettingOnAWithBSelected() async throws {
        let (rig, _, mock, address) = try await connect(.Icom.id51())
        try await rig.selectVFO(.b)
        await mock.reset()

        try await rig.setReceiverSetting(.ctcssTone, value: 885, vfo: .a)
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0xD0]), frame(address, Self.toneBody), frame(address, [0x07, 0xD1]),
        ])
    }

    @Test func failedSettingWriteStillRestoresAndReportsTheWriteError() async throws {
        let (rig, _, mock, address) = try await connect(.Icom.id51())
        await mock.setResponse(for: frame(address, Self.toneBody), response: reply(address, [0xFA]))

        let error = await #expect(throws: RigError.self) {
            try await rig.setReceiverSetting(.ctcssTone, value: 885, vfo: .b)
        }
        guard case .commandFailed = error else {
            Issue.record("Expected the write's rejection, got \(String(describing: error))")
            return
        }
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0xD1]), frame(address, Self.toneBody), frame(address, [0x07, 0xD0]),
        ])
    }

    @Test func failedDCDReadStillRestoresAndReportsTheReadError() async throws {
        let (rig, _, mock, address) = try await connect(.Icom.ic7000())
        await mock.setResponse(for: frame(address, [0x15, 0x01]),
                               response: reply(address, [0x15, 0x01, 0x07]))

        let error = await #expect(throws: RigError.self) { _ = try await rig.dcd(vfo: .b) }
        guard case .invalidResponse = error else {
            Issue.record("Expected the read's error, got \(String(describing: error))")
            return
        }
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0x01]), frame(address, [0x15, 0x01]), frame(address, [0x07, 0x00]),
        ])
    }

    @Test func rigctldExplicitVFOBRoutes() async throws {
        let (rig, _, mock, address) = try await connect(.Icom.ic7000())
        let handler = RigctldCommandHandler(rigController: rig)
        let line = try RigctldCommandParser().parse("N VFOB 5000")

        #expect(await handler.handle(line).returnCode == .ok)
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0x01]), frame(address, [0x10, 0x03]), frame(address, [0x07, 0x00]),
        ])
    }

    /// The ID-51 bench retest line (Documentation/BENCH_RUN_SHEET_v1.7.0.md, wave 9).
    @Test func id51RigctldCTCSSOnVFOB() async throws {
        let (rig, _, mock, address) = try await connect(.Icom.id51())
        let handler = RigctldCommandHandler(rigController: rig)
        let line = try RigctldCommandParser().parse("C VFOB 885")

        #expect(await handler.handle(line).returnCode == .ok)
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0xD1]), frame(address, Self.toneBody), frame(address, [0x07, 0xD0]),
        ])
    }

    /// Xiegu G90 / X6100 / X6200 act on the selected VFO (Hamlib addresses
    /// them with `0x25`), so receiver B while A is selected stays refused.
    @Test(arguments: [RadioDefinition.Xiegu.g90, .Xiegu.x6100, .Xiegu.x6200])
    func xieguStillRefusesBeforeIO(radio: RadioDefinition) async throws {
        let (rig, _, mock, _) = try await connect(radio)
        await #expect(throws: RigError.self) { _ = try await rig.dcd(vfo: .b) }
        await #expect(throws: RigError.self) {
            try await rig.setReceiverSetting(.tuningStep, value: 5000, vfo: .b)
        }
        #expect(await mock.recordedWrites.isEmpty)
    }
}
