import Foundation
import Testing
@testable import RigControl

/// Select-operate-restore on Icom radios that reach a VFO or band with `07`.
///
/// Bench finding, IC-9700, 2026-12-24 (Main = 445.800 FM selected, Sub =
/// 145.030 FM): `\get_vfo_info Sub` left the radio on Sub, so `07 D2`
/// answered Sub and `l AF` / `l STRENGTH` / memory writes acted on the Sub
/// band. Hamlib selects the current VFO again after the operation
/// (`set_vfo_curr(rig, vfo_save, ...)`, `icom.c:1573-1579`, `1786-1792`,
/// `2469-2470`, `2899-2900`; `rig.c:3366-3381`; Hamlib `ba5c3640c`).
@Suite struct IcomVFORestoreTests {

    private static func frame(_ address: UInt8, _ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD])
    }

    private static func reply(_ address: UInt8, _ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD])
    }

    private static func make(_ radio: RadioDefinition) async throws
        -> (IcomCIVProtocol, MockTransport, ([UInt8]) -> Data, ([UInt8]) -> Data) {
        let mock = MockTransport()
        let proto = try #require(radio.createProtocol(transport: mock) as? IcomCIVProtocol)
        try await proto.connect()
        // Leave out the IC-9700's satellite-mode read at connect (`16 5A`).
        await mock.reset()
        let address = await proto.civAddress
        return (proto, mock, { frame(address, $0) }, { reply(address, $0) })
    }

    private static func failure(_ error: RigError?) -> String? {
        if case .commandFailed(let message)? = error { return message }
        return nil
    }

    // MARK: - IC-9700 (Main/Sub bands, Main current)

    /// 145.030 MHz in CI-V BCD.
    private static let subHz: [UInt8] = [0x00, 0x00, 0x03, 0x45, 0x01]

    @Test func subFrequencyReadSelectsMainAgain() async throws {
        let (rig, mock, f, r) = try await Self.make(.Icom.ic9700())
        await mock.setResponse(for: f([0x03]), response: r([0x03] + Self.subHz))

        #expect(try await rig.getFrequency(vfo: .sub) == 145_030_000)
        #expect(await mock.recordedWrites == [f([0x07, 0xD1]), f([0x03]), f([0x07, 0xD0])])
    }

    @Test func subModeReadSelectsMainAgainAfterTheDataFlagRead() async throws {
        let (rig, mock, f, r) = try await Self.make(.Icom.ic9700())
        await mock.setResponse(for: f([0x04]), response: r([0x04, 0x05, 0x01]))
        await mock.setResponse(for: f([0x1A, 0x06]), response: r([0x1A, 0x06, 0x00, 0x00]))

        #expect(try await rig.getMode(vfo: .sub) == .fm)
        #expect(await mock.recordedWrites == [
            f([0x07, 0xD1]), f([0x04]), f([0x1A, 0x06]), f([0x07, 0xD0]),
        ])
    }

    @Test func subFrequencyWriteSelectsMainAgain() async throws {
        let (rig, mock, f, _) = try await Self.make(.Icom.ic9700())

        try await rig.setFrequency(145_030_000, vfo: .sub)
        #expect(await mock.recordedWrites == [f([0x07, 0xD1]), f([0x05] + Self.subHz), f([0x07, 0xD0])])
    }

    @Test func subModeWriteSelectsMainAgain() async throws {
        let (rig, mock, f, _) = try await Self.make(.Icom.ic9700())

        try await rig.setMode(.fm, vfo: .sub)
        // `06 05` (no filter byte on the IC-9700) and the `1A 06 00 00`
        // DATA-off follow-up both go to the Sub band.
        #expect(await mock.recordedWrites == [
            f([0x07, 0xD1]), f([0x06, 0x05]), f([0x1A, 0x06, 0x00, 0x00]), f([0x07, 0xD0]),
        ])
    }

    /// The restore runs when the radio NAKs the operation, and the caller
    /// sees the operation's error, as Hamlib reports `retval` before
    /// `retval2` (`icom.c:1576-1579`).
    @Test func rejectedWriteStillSelectsMainAgain() async throws {
        let (rig, mock, f, r) = try await Self.make(.Icom.ic9700())
        let write = f([0x05] + Self.subHz)
        await mock.setResponse(for: write, response: r([0xFA]))

        let error = await #expect(throws: RigError.self) {
            try await rig.setFrequency(145_030_000, vfo: .sub)
        }
        #expect(Self.failure(error) == "Radio rejected frequency 145030000 Hz")
        #expect(await mock.recordedWrites == [f([0x07, 0xD1]), write, f([0x07, 0xD0])])
    }

    @Test func rejectedReadStillSelectsMainAgain() async throws {
        let (rig, mock, f, r) = try await Self.make(.Icom.ic9700())
        await mock.setResponse(for: f([0x03]), response: r([0xFA]))

        await #expect(throws: RigError.self) { try await rig.getFrequency(vfo: .sub) }
        #expect(await mock.recordedWrites == [f([0x07, 0xD1]), f([0x03]), f([0x07, 0xD0])])
    }

    /// A rejected restore does not hide the operation's own error.
    @Test func operationErrorWinsOverARejectedRestore() async throws {
        let (rig, mock, f, r) = try await Self.make(.Icom.ic9700())
        let write = f([0x05] + Self.subHz)
        await mock.setResponse(for: write, response: r([0xFA]))
        await mock.setResponse(for: f([0x07, 0xD0]), response: r([0xFA]))

        let error = await #expect(throws: RigError.self) {
            try await rig.setFrequency(145_030_000, vfo: .sub)
        }
        #expect(Self.failure(error) == "Radio rejected frequency 145030000 Hz")
    }

    /// After a successful operation a rejected restore is reported: the
    /// radio is not where the caller expects it.
    @Test func rejectedRestoreAfterASuccessfulWriteIsReported() async throws {
        let (rig, mock, f, r) = try await Self.make(.Icom.ic9700())
        await mock.setResponse(for: f([0x07, 0xD0]), response: r([0xFA]))

        let error = await #expect(throws: RigError.self) {
            try await rig.setFrequency(145_030_000, vfo: .sub)
        }
        #expect(Self.failure(error) == "Radio rejected VFO selection")
    }

    /// `.main` is the current band after connect (`.a` implies Main on the
    /// IC-9700): the select is still sent, but no restore.
    @Test func mainReadSendsNoRestore() async throws {
        let (rig, mock, f, r) = try await Self.make(.Icom.ic9700())
        await mock.setResponse(for: f([0x03]), response: r([0x03] + Self.subHz))

        _ = try await rig.getFrequency(vfo: .main)
        #expect(await mock.recordedWrites == [f([0x07, 0xD0]), f([0x03])])
    }

    @Test func explicitSubSelectionIsKeptAndRestored() async throws {
        let (rig, mock, f, r) = try await Self.make(.Icom.ic9700())
        await mock.setResponse(for: f([0x03]), response: r([0x03] + Self.subHz))

        try await rig.selectVFO(.sub)
        #expect(await mock.recordedWrites == [f([0x07, 0xD1])])

        await mock.reset()
        await mock.setResponse(for: f([0x03]), response: r([0x03] + Self.subHz))
        _ = try await rig.getFrequency(vfo: .sub)
        #expect(await mock.recordedWrites == [f([0x07, 0xD1]), f([0x03])])

        await mock.reset()
        await mock.setResponse(for: f([0x03]), response: r([0x03] + Self.subHz))
        _ = try await rig.getFrequency(vfo: .main)
        #expect(await mock.recordedWrites == [f([0x07, 0xD0]), f([0x03]), f([0x07, 0xD1])])
    }

    @Test func explicitBandSelectionIsKept() async throws {
        let (rig, mock, f, _) = try await Self.make(.Icom.ic9700())

        try await rig.selectBand(.sub)
        try await rig.setFrequency(445_800_000, vfo: .main)
        #expect(await mock.recordedWrites == [
            f([0x07, 0xD1]),
            f([0x07, 0xD0]), f([0x05, 0x00, 0x00, 0x80, 0x45, 0x04]), f([0x07, 0xD1]),
        ])
    }

    /// The bench sequence: Main then Sub, as the poller reads them, ends
    /// with Main selected.
    @Test func pollingMainThenSubEndsOnMain() async throws {
        let (rig, mock, f, r) = try await Self.make(.Icom.ic9700())
        await mock.setResponse(for: f([0x03]), response: r([0x03] + Self.subHz))

        _ = try await rig.getFrequency(vfo: .main)
        _ = try await rig.getFrequency(vfo: .sub)
        let selects = await mock.recordedWrites.filter { $0.count == 7 && $0[4] == 0x07 }
        #expect(selects.last == f([0x07, 0xD0]))
    }

    // MARK: - IC-7600 (Main/Sub, 07 D2 readback)

    /// A `07 D2` reading becomes the selection to restore, as Hamlib's
    /// `rig_get_vfo` stores it (`rig.c:4306-4311`).
    @Test func ic7600ReadSelectionIsWhatIsRestored() async throws {
        let (rig, mock, f, r) = try await Self.make(.Icom.ic7600())
        await mock.setResponse(for: f([0x07, 0xD2]), response: r([0x07, 0xD2, 0x01]))

        #expect(try await rig.selectedVFO() == .sub)
        await mock.reset()
        try await rig.setFrequency(14_074_000, vfo: .main)
        #expect(await mock.recordedWrites == [
            f([0x07, 0xD0]), f([0x05, 0x00, 0x40, 0x07, 0x14, 0x00]), f([0x07, 0xD1]),
        ])
    }

    // MARK: - IC-7100 (VFO A/B)

    @Test func ic7100VFOBReadSelectsVFOAAgain() async throws {
        let (rig, mock, f, r) = try await Self.make(.Icom.ic7100())
        await mock.setResponse(for: f([0x03]), response: r([0x03, 0x00, 0x40, 0x07, 0x14, 0x00]))

        #expect(try await rig.getFrequency(vfo: .b) == 14_074_000)
        #expect(await mock.recordedWrites == [f([0x07, 0x01]), f([0x03]), f([0x07, 0x00])])
    }

    @Test func ic7100VFOAWriteSendsNoRestore() async throws {
        let (rig, mock, f, _) = try await Self.make(.Icom.ic7100())

        try await rig.setFrequency(14_074_000, vfo: .a)
        #expect(await mock.recordedWrites == [f([0x07, 0x00]), f([0x05, 0x00, 0x40, 0x07, 0x14, 0x00])])
    }

    @Test func ic7100ExplicitVFOBIsKept() async throws {
        let (rig, mock, f, _) = try await Self.make(.Icom.ic7100())

        try await rig.selectVFO(.b)
        try await rig.setFrequency(14_074_000, vfo: .a)
        try await rig.setFrequency(14_076_000, vfo: .b)
        #expect(await mock.recordedWrites == [
            f([0x07, 0x01]),
            f([0x07, 0x00]), f([0x05, 0x00, 0x40, 0x07, 0x14, 0x00]), f([0x07, 0x01]),
            f([0x07, 0x01]), f([0x05, 0x00, 0x60, 0x07, 0x14, 0x00]),
        ])
    }
}
