import Foundation
import Testing
@testable import RigControl

/// The IC-7400 is driven as the IC-746PRO, as Hamlib drives it
/// (`ic746pro_caps`, `rigs/icom/ic746.c:418` at ba5c3640c): VFO A/B only
/// (`IC746_VFO_ALL`, `ic746.c:62`), `targetable_vfo = 0` (`ic746.c:464`),
/// address 0x66 (`ic746.c:402`), and no filter byte on mode set
/// (`icom.c:2216-2229`). Through v1.5.0 it used the IC-7600's Main/Sub
/// command set and sent `07 D0` / `07 D1`.
@Suite struct IC7400CommandSetTests {

    private static let address: UInt8 = 0x66
    private static let ack = Data([0xFE, 0xFE, 0xE0, address, 0xFB, 0xFD])

    private func frame(_ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, Self.address, 0xE0] + body + [0xFD])
    }

    private func make() async throws -> (IcomCIVProtocol, MockTransport) {
        let mock = MockTransport()
        let rig = try #require(RadioDefinition.Icom.ic7400().createProtocol(transport: mock) as? IcomCIVProtocol)
        try await mock.open()
        return (rig, mock)
    }

    /// Any `07 D0` / `07 D1` (Main/Sub select) on the wire.
    private func mainSubSelects(_ writes: [Data]) -> [Data] {
        writes.filter { $0.count == 7 && $0[4] == 0x07 && ($0[5] == 0xD0 || $0[5] == 0xD1) }
    }

    @Test func usesTheIC746PROCommandSet() async throws {
        let (rig, _) = try await make()
        let commandSet = try #require(await rig.commandSet as? IC746CommandSet)
        #expect(commandSet.vfoModel == .targetable)
        #expect(!commandSet.requiresModeFilter)
        #expect(!commandSet.supportsDataMode)
        #expect(commandSet.echoesCommands)
        #expect(await rig.civAddress == Self.address)
    }

    /// 14.074 MHz is `00 40 07 14 00` in CI-V BCD.
    @Test(arguments: [(VFO.a, UInt8(0x00)), (VFO.b, UInt8(0x01))])
    func frequencySelectsVFOAOrB(_ vfo: VFO, code: UInt8) async throws {
        let (rig, mock) = try await make()
        try await rig.setFrequency(14_074_000, vfo: vfo)
        let writes = await mock.recordedWrites
        // VFO B is selected back to A, the current VFO (IcomCIVProtocol+VFORestore).
        let restore = vfo == .a ? [] : [frame([0x07, 0x00])]
        #expect(writes == [frame([0x07, code]), frame([0x05, 0x00, 0x40, 0x07, 0x14, 0x00])] + restore)
        #expect(mainSubSelects(writes).isEmpty)
    }

    /// `06 01` (USB) with no filter byte, and never the `0x26` form.
    @Test func modeHasNoFilterByte() async throws {
        let (rig, mock) = try await make()
        try await rig.setMode(.usb, vfo: .a)
        let writes = await mock.recordedWrites
        #expect(writes == [frame([0x07, 0x00]), frame([0x06, 0x01])])
        #expect(!writes.contains { $0.count > 4 && $0[4] == 0x26 })
    }

    /// The echo of a command on the CI-V bus is skipped before the reply.
    @Test func skipsTheBusEcho() async throws {
        let (rig, mock) = try await make()
        let reply = Data([0xFE, 0xFE, 0xE0, Self.address, 0x03, 0x00, 0x40, 0x07, 0x14, 0x00, 0xFD])
        await mock.setChunkedResponse([frame([0x07, 0x00]), Self.ack, frame([0x03]), reply])
        #expect(try await rig.getFrequency(vfo: .a) == 14_074_000)
    }

    /// Split TX mode goes through XCHG, as `icom_set_split_mode` does for a
    /// radio without RIG_TARGETABLE_MODE and with XCHG
    /// (`icom.c:6409-6425`): `07 B0`, `06 <mode>`, `07 B0`.
    @Test func splitModeExchangesVFOs() async throws {
        let (rig, mock) = try await make()
        try await rig.setSplitMode(.cw, selectedVFO: .a)
        let writes = await mock.recordedWrites
        #expect(writes.first == frame([0x07, 0xB0]))
        #expect(writes.last == frame([0x07, 0xB0]))
        #expect(writes.contains(frame([0x06, 0x03])))
        #expect(mainSubSelects(writes).isEmpty)
    }

    /// A rigctld split TX frequency (`I`) with split on: XCHG / `05` / XCHG
    /// (`icom_set_split_freq`, `icom.c:6088-6107`, Hamlib `ba5c3640c`) inside
    /// `rig_set_split_freq`'s assisted `07 01` ... `07 00` (`rig.c:5495-5562`),
    /// with no Main/Sub `07 D1`. Until wave 4 (2026-12-25) the wrap was left
    /// out (`0F`, `07 B0`, `05 f`, `07 B0`); see IcomCIVProtocol+SplitFrequency.
    @Test func splitFrequencyTargetsVFOB() async throws {
        let rig = try RigController(radio: .Icom.ic7400(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = await proto.transport as! MockSerialTransport
        await mock.reset()
        await mock.setResponse(for: frame([0x0F]), response: Data([0xFE, 0xFE, 0xE0, Self.address, 0x0F, 0x01, 0xFD]))
        try await rig.setRigctldSplitFrequency(14_076_000)
        #expect(await mock.recordedWrites == [
            frame([0x0F]), frame([0x07, 0x01]),
            frame([0x07, 0xB0]), frame([0x05, 0x00, 0x60, 0x07, 0x14, 0x00]), frame([0x07, 0xB0]),
            frame([0x07, 0x00]),
        ])
    }
}
