import Foundation
import Testing
@testable import RigControl

/// Frequency and mode on another VFO, on Icom-family radios without select
/// routing (`requiresVFOSelection` false; IcomCIVProtocol+VFORestore).
///
/// Hamlib `ba5c3640c` declares these models `targetable_vfo = 0` with
/// `set_vfo = icom_set_vfo` (`ic7200.c:184` / `260`, `id51.c:126` / `191`),
/// so `rig_set_freq` / `rig_set_mode` select the target VFO, operate and
/// select the saved VFO again, also after a failed operation (`rig.c:2992`,
/// `3094-3100`, `3649`). Through wave 7 an explicit `.a` with VFO B selected
/// wrote VFO B.
@Suite struct IcomNoSelectRoutingVFOTests {

    private static let routed: [(String, RadioDefinition)] = [
        ("IC-7000", .Icom.ic7000()), ("IC-703", .Icom.ic703()), ("IC-718", .Icom.ic718()),
        ("IC-7200", .Icom.ic7200()), ("IC-735", .Icom.ic735()), ("IC-7410", .Icom.ic7410()),
        ("IC-751", .Icom.ic751()), ("IC-R6", .Icom.icR6()), ("IC-R7100", .Icom.icR7100()),
        ("IC-R75", .Icom.icR75()), ("IC-RX7", .Icom.icRX7()), ("ID-31", .Icom.id31()),
        ("ID-51", .Icom.id51()), ("ID-52", .Icom.id52()), ("ID-52 PLUS", .Icom.id52Plus()),
    ]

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

    /// `05` for 14.100 MHz.
    private static let write14100: [UInt8] = [0x05, 0x00, 0x00, 0x10, 0x14, 0x00]

    @Test("Explicit A with B selected: select A, write, select B", arguments: routed.map(\.0))
    func explicitAWithBSelectedSelectsAndRestores(name: String) async throws {
        let radio = try #require(Self.routed.first { $0.0 == name }?.1)
        let (rig, proto, mock, address) = try await connect(radio)
        try await rig.selectVFO(.b)
        let selectA = try #require(await proto.vfoSelectCommand(.a))
        let selectB = try #require(await proto.vfoSelectCommand(.b))
        await mock.reset()

        try await rig.setFrequency(14_100_000, vfo: .a)

        #expect(await mock.recordedWrites == [
            frame(address, selectA.command + selectA.data),
            frame(address, Self.write14100),
            frame(address, selectB.command + selectB.data),
        ])
    }

    @Test("Writing the selected VFO is one bare frame", arguments: routed.map(\.0))
    func writingTheSelectedVFOSendsNoSelect(name: String) async throws {
        let radio = try #require(Self.routed.first { $0.0 == name }?.1)
        let (rig, _, mock, address) = try await connect(radio)

        try await rig.setFrequency(14_100_000, vfo: .a)
        #expect(await mock.recordedWrites == [frame(address, Self.write14100)])

        try await rig.selectVFO(.b)
        await mock.reset()
        try await rig.setFrequency(14_100_000, vfo: .b)
        #expect(await mock.recordedWrites == [frame(address, Self.write14100)])
    }

    /// ID-51 (bench-verified): Main / Sub are `07 D0` / `07 D1`.
    @Test func id51ExactBytes() async throws {
        let (rig, _, mock, address) = try await connect(.Icom.id51())
        try await rig.setFrequency(145_500_000, vfo: .a)
        let write145500: [UInt8] = [0x05, 0x00, 0x00, 0x50, 0x45, 0x01]
        #expect(await mock.recordedWrites == [frame(address, write145500)])

        try await rig.selectVFO(.b)
        await mock.reset()
        try await rig.setFrequency(145_500_000, vfo: .a)
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0xD0]), frame(address, write145500), frame(address, [0x07, 0xD1]),
        ])
    }

    @Test func explicitBWithASelectedSelectsBAndRestoresA() async throws {
        let (rig, _, mock, address) = try await connect(.Icom.ic7200())
        try await rig.setFrequency(14_100_000, vfo: .b)
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0x01]), frame(address, Self.write14100), frame(address, [0x07, 0x00]),
        ])
    }

    @Test func modeOnAWithBSelected() async throws {
        let (rig, _, mock, address) = try await connect(.Icom.ic718())
        try await rig.selectVFO(.b)
        await mock.reset()

        try await rig.setMode(.usb, vfo: .a)

        let writes = await mock.recordedWrites
        #expect(writes.first == frame(address, [0x07, 0x00]))
        #expect(writes.last == frame(address, [0x07, 0x01]))
        #expect(writes.count == 3)
        #expect(writes[1].prefix(5) == frame(address, [0x06]).prefix(5))
    }

    @Test func readOnAWithBSelected() async throws {
        let (rig, _, mock, address) = try await connect(.Icom.ic7200())
        try await rig.selectVFO(.b)
        await mock.reset()
        await mock.setResponse(
            for: frame(address, [0x03]),
            response: Data([0xFE, 0xFE, 0xE0, address, 0x03, 0x00, 0x00, 0x10, 0x14, 0x00, 0xFD]))

        #expect(try await rig.frequency(vfo: .a, cached: false) == 14_100_000)
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0x00]), frame(address, [0x03]), frame(address, [0x07, 0x01]),
        ])
    }

    @Test func failedWriteStillRestoresAndReportsTheWriteError() async throws {
        let (rig, _, mock, address) = try await connect(.Icom.ic7200())
        try await rig.selectVFO(.b)
        await mock.reset()
        await mock.setResponse(
            for: frame(address, Self.write14100),
            response: Data([0xFE, 0xFE, 0xE0, address, 0xFA, 0xFD]))

        await #expect(throws: RigError.self) {
            try await rig.setFrequency(14_100_000, vfo: .a)
        }
        let writes = await mock.recordedWrites
        #expect(writes.first == frame(address, [0x07, 0x00]))
        #expect(writes.last == frame(address, [0x07, 0x01]))
        #expect(writes.dropFirst().dropLast().allSatisfy { $0 == frame(address, Self.write14100) })
    }

    /// The IF filter write resends the selected VFO's mode, so its mode
    /// read must not select VFO A.
    @Test func ifFilterReadsTheSelectedVFOMode() async throws {
        let (rig, proto, mock, address) = try await connect(.Icom.ic7200())
        try await rig.selectVFO(.b)
        await mock.reset()
        await mock.setResponse(
            for: frame(address, [0x04]),
            response: Data([0xFE, 0xFE, 0xE0, address, 0x04, 0x03, 0x01, 0xFD]))

        try await proto.setIFFilter(.filter2)

        let writes = await mock.recordedWrites
        #expect(writes.first == frame(address, [0x04]))
        #expect(writes.last == frame(address, [0x06, 0x03, 0x02]))
        #expect(!writes.contains { $0.count > 4 && $0[4] == 0x07 })
    }

    /// Hamlib reaches these with `0x25` (`xiegu.c:588`, `756`, `956`); not
    /// modelled, so the selected VFO is still written.
    @Test(arguments: [RadioDefinition.Xiegu.g90, .Xiegu.x6100, .Xiegu.x6200])
    func xieguIsUnchanged(radio: RadioDefinition) async throws {
        let (rig, _, mock, address) = try await connect(radio)
        try await rig.selectVFO(.b)
        await mock.reset()
        try await rig.setFrequency(14_100_000, vfo: .a)
        #expect(await mock.recordedWrites == [frame(address, Self.write14100)])
    }

    /// rigctld `F` with no VFO token is `RIG_VFO_CURR`: one frame; `F VFOA`
    /// is routed.
    @Test func rigctldCurrentAndExplicitTokens() async throws {
        let (rig, _, mock, address) = try await connect(.Icom.ic7200())
        let handler = RigctldCommandHandler(rigController: rig)
        let parser = RigctldCommandParser()
        #expect(await handler.handle(try RigctldRequest.parse("V VFOB", parser: parser)).returnCode == .ok)
        await mock.reset()

        #expect(await handler.handle(try RigctldRequest.parse("F 14100000", parser: parser)).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame(address, Self.write14100)])

        await mock.reset()
        #expect(await handler.handle(try RigctldRequest.parse("F VFOA 14100000", parser: parser)).returnCode == .ok)
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0x00]), frame(address, Self.write14100), frame(address, [0x07, 0x01]),
        ])
    }
}
