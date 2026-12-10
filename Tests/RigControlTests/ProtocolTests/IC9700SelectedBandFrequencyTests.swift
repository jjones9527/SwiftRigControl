import Foundation
import Testing
@testable import RigControl

/// The IC-9700 bench finding of 2026-12-09 (USB CI-V and LAN): with UHF
/// (444.100 MHz) selected on the front panel and the Sub band on 145.030 MHz,
/// the radio answered `03` with 145.030 MHz and `25 00` with 444.100 MHz.
/// `frequency(vfo: .a)` and rigctld `f` sent `07 00` + `03` and reported the
/// Sub band; Hamlib (`rigctl -m 3081 f`) sends `25 00` and reports UHF.
///
/// `IC9700BandsModel` (test support) models that radio.
@Suite struct IC9700SelectedBandFrequencyTests {

    private static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    private static func makeRig(rejects25: Bool = false) async throws
        -> (RigController, EchoingCIVRadio, IC9700BandsModel) {
        let radio = EchoingCIVRadio()
        let bands = IC9700BandsModel(rejectsSelectedVFOCommands: rejects25)
        await radio.setResponder { body, radio in bands.answer(body, radio) }
        let rig = try RigController(radio: .Icom.ic9700(civAddress: nil), transport: radio)
        try await rig.connect()
        return (rig, radio, bands)
    }

    /// Frames written after `start`, as hex.
    private static func writes(_ radio: EchoingCIVRadio, from start: Int) async -> [String] {
        await radio.wire.dropFirst(start).filter(\.sent).map { hex($0.bytes) }
    }

    @Test func vfoAReadsTheSelectedBandWithTheHardwareFrames() async throws {
        let (rig, radio, _) = try await Self.makeRig()
        let start = await radio.wire.count

        #expect(try await rig.frequency(vfo: .a, cached: false) == 444_100_000)

        let wire = await radio.wire.dropFirst(start).map { Self.hex($0.bytes) }
        // The bench frames: echo, then the selected band's VFO.
        #expect(wire == ["fe fe a2 e0 25 00 fd",
                         "fe fe a2 e0 25 00 fd",
                         "fe fe e0 a2 25 00 00 00 10 44 04 fd"])
        #expect(await radio.pending.isEmpty)
    }

    @Test func vfoAWriteLandsOnTheBandTheReadReports() async throws {
        let (rig, radio, bands) = try await Self.makeRig()
        let start = await radio.wire.count

        try await rig.setFrequency(444_200_000, vfo: .a)

        #expect(await Self.writes(radio, from: start) == ["fe fe a2 e0 25 00 00 00 20 44 04 fd"])
        #expect(bands.mainSelectedHz == 444_200_000)
        #expect(bands.subSelectedHz == 145_030_000, "The Sub band was retuned")
        #expect(try await rig.frequency(vfo: .a, cached: false) == 444_200_000)
    }

    @Test func vfoBIsTheUnselectedVFOUntilItIsSelected() async throws {
        let (rig, radio, bands) = try await Self.makeRig()
        let start = await radio.wire.count

        #expect(try await rig.frequency(vfo: .b, cached: false) == 446_000_000)
        try await rig.setFrequency(446_100_000, vfo: .b)
        #expect(bands.mainUnselectedHz == 446_100_000)
        #expect(await Self.writes(radio, from: start) == ["fe fe a2 e0 25 01 fd",
                                                          "fe fe a2 e0 25 01 00 00 10 46 04 fd"])

        // icom_get_vfo_number_x25x26: once B is current, B is 0x00, A 0x01.
        // `07 01` acts on the CI-V operating band, so select Main first (the
        // 4-state Main-B selection).
        try await rig.selectVFO(.main)
        try await rig.selectVFO(.b)
        #expect(try await rig.frequency(vfo: .b, cached: false) == 446_100_000)
        #expect(try await rig.frequency(vfo: .a, cached: false) == 444_100_000)
        let tail = await Self.writes(radio, from: start).suffix(4)
        #expect(Array(tail) == ["fe fe a2 e0 07 d0 fd", "fe fe a2 e0 07 01 fd",
                                "fe fe a2 e0 25 00 fd", "fe fe a2 e0 25 01 fd"])
    }

    @Test func subStillReadsTheSubBandAndDoesNotMoveVFOA() async throws {
        let (rig, _, _) = try await Self.makeRig()
        // The bridge sequence on the bench: \get_vfo_info Main, Sub, then f.
        #expect(try await rig.frequency(vfo: .main, cached: false) == 444_100_000)
        #expect(try await rig.frequency(vfo: .sub, cached: false) == 145_030_000)
        #expect(try await rig.frequency(vfo: .a, cached: false) == 444_100_000)
    }

    @Test func bridgeGetAndSetFrequencyUseTheSelectedBand() async throws {
        let (rig, radio, bands) = try await Self.makeRig()
        let handler = RigctldCommandHandler(rigController: rig)

        #expect(await handler.handle(.getFrequency).formatDefault() == "444100000\n")
        let start = await radio.wire.count
        #expect(await handler.handle(.setFrequency(hz: 444_125_000)).returnCode == .ok)
        #expect(await Self.writes(radio, from: start) == ["fe fe a2 e0 25 00 00 50 12 44 04 fd"])
        #expect(bands.mainSelectedHz == 444_125_000)
        #expect(bands.subSelectedHz == 145_030_000)
        #expect(await handler.handle(.getFrequency).formatDefault() == "444125000\n")
        #expect(await radio.pending.isEmpty)
    }

    /// Satellite mode NAKs 0x25 (icom.c:7485): reads fall back to `07` + `03`
    /// for that call; writes report the NAK rather than retune the band the
    /// CI-V pointer is on.
    @Test func nakedSelectedVFOCommand() async throws {
        let (rig, radio, bands) = try await Self.makeRig(rejects25: true)
        let start = await radio.wire.count

        #expect(try await rig.frequency(vfo: .a, cached: false) == 145_030_000)
        #expect(await Self.writes(radio, from: start) == ["fe fe a2 e0 25 00 fd",
                                                          "fe fe a2 e0 07 00 fd",
                                                          "fe fe a2 e0 03 fd"])
        await #expect(throws: RigError.self) { try await rig.setFrequency(145_100_000, vfo: .a) }
        #expect(bands.subSelectedHz == 145_030_000)
        #expect(await radio.pending.isEmpty)
    }
}
