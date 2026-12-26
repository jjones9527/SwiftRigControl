import Foundation
import Testing
@testable import RigControl

/// rigctld `I` (split TX frequency) on Icom, as Hamlib's
/// `icom_set_split_freq` (`icom.c:6004-6200`, Hamlib `ba5c3640c`): `0x25` on
/// `x25x26_always` models, else XCHG / `05` / XCHG, else select-write-restore.
/// Measured with rigctl at 814b01163: IC-7600 and IC-7100 `0F 01`, `07 B0`,
/// `03`, `05 f`, `07 B0`; IC-7300 `0F 01`, `25 01 f` (after its session-start
/// `07 00` / `25 00`).
@Suite struct IcomSplitFrequencyTests {

    private let parser = RigctldCommandParser()

    private func make(_ radio: RadioDefinition, selected: UInt8? = nil, split: UInt8 = 0x00) async throws
        -> (RigController, RigctldCommandHandler, MockTransport, (([UInt8]) -> Data)) {
        let mock = MockTransport()
        let rig = try RigController(radio: radio, transport: mock)
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let address = await proto.civAddress
        let frame = { (body: [UInt8]) in Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
        if let selected {
            await mock.setResponse(for: frame([0x07, 0xD2]), response: Data([0xFE, 0xFE, 0xE0, address, 0x07, 0xD2, selected, 0xFD]))
        }
        try await rig.connect()
        await mock.reset()
        await mock.setResponse(for: frame([0x0F]), response: Data([0xFE, 0xFE, 0xE0, address, 0x0F, split, 0xFD]))
        return (rig, RigctldCommandHandler(rigController: rig), mock, frame)
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: parser))
    }

    /// 14.080 MHz in CI-V BCD.
    private let hz: [UInt8] = [0x00, 0x00, 0x08, 0x14, 0x00]

    // MARK: - XCHG models

    @Test(arguments: [RadioDefinition.Icom.ic7600(), .Icom.ic7100()])
    func exchangeModelsSwapWriteSwapWithNoSelect(radio: RadioDefinition) async throws {
        let (_, handler, mock, frame) = try await make(radio)

        #expect(try await run("I 14080000", handler).returnCode == .ok)
        // `0F` is our split-state read (Hamlib uses its cache); Hamlib also
        // sends an unused `03` before the `05`.
        #expect(await mock.recordedWrites == [
            frame([0x0F]), frame([0x0F, 0x01]),
            frame([0x07, 0xB0]), frame([0x05] + hz), frame([0x07, 0xB0]),
        ])
    }

    /// The operator on Sub: the same bytes, and the write lands on Main.
    @Test func ic7600OnSubWritesMain() async throws {
        let (rig, _, mock, frame) = try await make(.Icom.ic7600(), selected: 0x01, split: 0x01)
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)

        #expect(try await proto.setSplitTransmitFrequency(14_080_000) == .main)
        #expect(await mock.recordedWrites == [
            frame([0x07, 0xB0]), frame([0x05] + hz), frame([0x07, 0xB0]),
        ])
    }

    /// A refused write exchanges back before the error is reported (Hamlib
    /// returns without the second XCHG, `icom.c:6097-6100`).
    @Test func refusedWriteExchangesBack() async throws {
        let (_, handler, mock, frame) = try await make(.Icom.ic7600(), split: 0x01)
        await mock.setResponse(for: frame([0x05] + hz), response: Data([0xFE, 0xFE, 0xE0, 0x7A, 0xFA, 0xFD]))

        #expect(try await run("I 14080000", handler).returnCode != .ok)
        #expect(await mock.recordedWrites == [
            frame([0x0F]), frame([0x07, 0xB0]), frame([0x05] + hz), frame([0x07, 0xB0]),
        ])
    }

    // MARK: - 0x25 models (no XCHG on the IC-7300)

    @Test func ic7300WritesTheUnselectedVFOWith25() async throws {
        let (_, handler, mock, frame) = try await make(.Icom.ic7300(), split: 0x01)

        #expect(try await run("I 14080000", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame([0x0F]), frame([0x25, 0x01] + hz)])
    }

    /// The `0x25` byte is relative: still `01` with VFO B selected.
    @Test func ic7300OnVFOBStillWrites2501() async throws {
        let (_, handler, mock, frame) = try await make(.Icom.ic7300(), split: 0x01)
        #expect(try await run("V VFOB", handler).returnCode == .ok)
        await mock.reset()
        await mock.setResponse(for: frame([0x0F]), response: Data([0xFE, 0xFE, 0xE0, 0x94, 0x0F, 0x01, 0xFD]))

        #expect(try await run("I 14080000", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame([0x0F]), frame([0x25, 0x01] + hz)])
    }

    /// Firmware without `0x25`: select VFO B, write, select VFO A again.
    @Test func ic7300FallsBackToSelectWhen25IsRefused() async throws {
        let (_, handler, mock, frame) = try await make(.Icom.ic7300(), split: 0x01)
        await mock.setResponse(for: frame([0x25, 0x01] + hz), response: Data([0xFE, 0xFE, 0xE0, 0x94, 0xFA, 0xFD]))

        #expect(try await run("I 14080000", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [
            frame([0x0F]), frame([0x25, 0x01] + hz),
            frame([0x07, 0x01]), frame([0x05] + hz), frame([0x07, 0x00]),
        ])
    }

    /// The IC-7610's `0x25` byte is absolute: Sub `01`, Main `00`.
    @Test(arguments: [(UInt8(0x00), UInt8(0x01)), (0x01, 0x00)])
    func ic7610AddressesTheOtherReceiverAbsolutely(selected: UInt8, number: UInt8) async throws {
        let (_, handler, mock, frame) = try await make(.Icom.ic7610(), selected: selected, split: 0x01)

        #expect(try await run("I 14080000", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame([0x0F]), frame([0x25, number] + hz)])
    }

    // MARK: - Assisted XCHG (IC-746PRO / IC-7400)

    /// Hamlib wraps XCHG in `rig_set_split_freq`'s assisted select of the TX
    /// VFO and back (`rig.c:5495-5562` at ba5c3640c). rigctl against a CI-V
    /// fake, IC-746PRO, `V VFOA` then `I 14100000` with split off:
    /// `0F 01`, `07 01`, `07 B0`, `03`, `05 f`, `07 B0`, `07 00` (`03` is
    /// Hamlib's unused read, see the file note). Until wave 4 (2026-12-25)
    /// this sent `0F 01`, `07 B0`, `05 f`, `07 B0`.
    @Test(arguments: [RadioDefinition.Icom.ic746PRO(), .Icom.ic7400()])
    func assistedModelsWrapTheExchange(radio: RadioDefinition) async throws {
        let (_, handler, mock, frame) = try await make(radio)

        #expect(try await run("I 14080000", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [
            frame([0x0F]), frame([0x0F, 0x01]), frame([0x07, 0x01]),
            frame([0x07, 0xB0]), frame([0x05] + hz), frame([0x07, 0xB0]), frame([0x07, 0x00]),
        ])
    }

    /// The other models Hamlib wraps the same way, measured with rigctl
    /// against a CI-V fake at `ba5c3640c` (2026-12-25), `V VFOA` then
    /// `I 14100000`: `0F 01`, `07 01`, `07 B0`, `03`, `05 f`, `07 B0`, `07 00`
    /// (IC-706 / MkII / MkIIG, IC-703, IC-718, IC-746, IC-7000, IC-7200,
    /// IC-7410); `07 D1` ... `07 D0` on the IC-756 / PRO / PROII / PROIII.
    /// The IC-7700 sends no wrap (`0F 01`, `07 B0`, `03`, `05 f`, `07 B0`).
    @Test(arguments: [
        (RadioDefinition.Icom.ic706(), UInt8(0x01), UInt8(0x00)), (.Icom.ic706MKII(), 0x01, 0x00),
        (.Icom.ic706MKIIG(), 0x01, 0x00), (.Icom.ic703(), 0x01, 0x00), (.Icom.ic718(), 0x01, 0x00),
        (.Icom.ic746(), 0x01, 0x00), (.Icom.ic7000(), 0x01, 0x00), (.Icom.ic7200(), 0x01, 0x00),
        (.Icom.ic7410(), 0x01, 0x00), (.Icom.ic756(), 0xD1, 0xD0), (.Icom.ic756PRO(), 0xD1, 0xD0),
        (.Icom.ic756PROII(), 0xD1, 0xD0), (.Icom.ic756PROIII(), 0xD1, 0xD0),
    ])
    func measuredAssistedModelsWrapTheExchange(radio: RadioDefinition, select: UInt8, restore: UInt8) async throws {
        let (_, handler, mock, frame) = try await make(radio)

        #expect(try await run("I 14080000", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [
            frame([0x0F]), frame([0x0F, 0x01]), frame([0x07, select]),
            frame([0x07, 0xB0]), frame([0x05] + hz), frame([0x07, 0xB0]), frame([0x07, restore]),
        ])
    }

    /// With VFO B selected the TX VFO is A: `07 00` ... `07 01`.
    @Test func ic746PROOnVFOBWrapsWithVFOA() async throws {
        let (rig, _, mock, frame) = try await make(.Icom.ic746PRO(), split: 0x01)
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        try await proto.selectVFO(.b)
        await mock.reset()

        #expect(try await proto.setSplitTransmitFrequency(14_080_000) == .a)
        #expect(await mock.recordedWrites == [
            frame([0x07, 0x00]), frame([0x07, 0xB0]), frame([0x05] + hz), frame([0x07, 0xB0]), frame([0x07, 0x01]),
        ])
    }

    /// A rejected write exchanges back, then selects the receive VFO.
    @Test func ic746PRORejectedWriteRestores() async throws {
        let (rig, _, mock, frame) = try await make(.Icom.ic746PRO(), split: 0x01)
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let address = await proto.civAddress
        await mock.setResponse(for: frame([0x05] + hz), response: Data([0xFE, 0xFE, 0xE0, address, 0xFA, 0xFD]))

        await #expect(throws: RigError.self) { _ = try await proto.setSplitTransmitFrequency(14_080_000) }
        #expect(await mock.recordedWrites == [
            frame([0x07, 0x01]), frame([0x07, 0xB0]), frame([0x05] + hz), frame([0x07, 0xB0]), frame([0x07, 0x00]),
        ])
    }

    // MARK: - No XCHG, no 0x25

    /// IC-9100 / IC-910H (`no_xchg`, not targetable, A/B on Main and Sub):
    /// Hamlib writes Main's VFO B, `07 01`, `05 f`, `07 00`
    /// (`icom.c:6142-6183`, `rig.c:4136`, `misc.c:2252-2292`,
    /// `ic9700.c:578-593` at ba5c3640c). Through v1.6.0 this wrote Sub
    /// (`07 D1`, `05 f`, `07 D0`).
    @Test(arguments: [RadioDefinition.Icom.ic9100(), .Icom.ic910H()])
    func mainSubABModelsWriteMainVFOB(radio: RadioDefinition) async throws {
        let (_, handler, mock, frame) = try await make(radio, split: 0x01)

        #expect(try await run("I 14080000", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [
            frame([0x0F]), frame([0x07, 0x01]), frame([0x05] + hz), frame([0x07, 0x00]),
        ])
    }

    /// A rejected write still selects VFO A again.
    @Test func ic9100RejectedWriteRestoresVFOA() async throws {
        let (rig, _, mock, frame) = try await make(.Icom.ic9100(), split: 0x01)
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        await mock.setResponse(for: frame([0x05] + hz), response: Data([0xFE, 0xFE, 0xE0, 0x7C, 0xFA, 0xFD]))

        await #expect(throws: RigError.self) { _ = try await proto.setSplitTransmitFrequency(14_080_000) }
        #expect(await mock.recordedWrites == [frame([0x07, 0x01]), frame([0x05] + hz), frame([0x07, 0x00])])
    }

    /// With Sub selected the TX VFO is Main, which these radios reach as
    /// VFO A: `07 00`, `05 f`, `07 01`. Hamlib `ba5c3640c` (rigctl against a
    /// CI-V fake, PARITY_STATUS_2026-12-24_wave3.md): `07 00`, `16 5A`,
    /// `07 00`, `05 f`, `07 01`, `07 01`. Until wave 4 (2026-12-25) this sent
    /// `07 D0`, `05 f`, `07 D1`.
    @Test(arguments: [RadioDefinition.Icom.ic9100(), .Icom.ic910H()])
    func mainSubABModelsOnSubWriteVFOA(radio: RadioDefinition) async throws {
        let (rig, _, mock, frame) = try await make(radio, split: 0x01)
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        try await proto.selectVFO(.sub)
        #expect(await mock.recordedWrites == [frame([0x07, 0x01])])
        await mock.reset()

        #expect(try await proto.setSplitTransmitFrequency(14_080_000) == .main)
        #expect(await mock.recordedWrites == [frame([0x07, 0x00]), frame([0x05] + hz), frame([0x07, 0x01])])
    }

    /// Through the bridge: `V Sub` then `I` (Hamlib frames as above).
    @Test func ic9100BridgeOnSubWritesVFOA() async throws {
        let (_, handler, mock, frame) = try await make(.Icom.ic9100(), split: 0x01)
        #expect(try await run("V Sub", handler).returnCode == .ok)
        #expect(try await run("I 14080000", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [
            frame([0x07, 0x01]), frame([0x0F]), frame([0x07, 0x00]), frame([0x05] + hz), frame([0x07, 0x01]),
        ])
    }

    /// Split mode on the IC-9100 reaches the same VFO as the split TX
    /// frequency. Hamlib `ba5c3640c` writes it to the receive VFO instead
    /// (`rig.c:5962`, `icom.c:6459`); see IcomCIVProtocol+SplitMode.
    @Test func ic9100SplitModeUsesMainVFOB() async throws {
        let (rig, _, mock, frame) = try await make(.Icom.ic9100())
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        await IcomHamlibPassbandTests.answerReads(mock, address: 0x7C)

        try await proto.setSplitMode(.usb)
        let writes = await mock.recordedWrites
        #expect(writes.first == frame([0x07, 0x01]))
        #expect(writes.last == frame([0x07, 0x00]))
        #expect(writes.contains { $0.count > 5 && $0[4] == 0x06 && $0[5] == 0x01 })
        #expect(!writes.contains(frame([0x07, 0xD1])))
    }
}
