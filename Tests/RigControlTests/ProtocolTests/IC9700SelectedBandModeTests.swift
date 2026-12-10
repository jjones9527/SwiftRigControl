import Foundation
import Testing
@testable import RigControl

/// The IC-9700 bench finding of 2026-12-09 (LAN): with UHF 444.100 MHz
/// selected and the Sub band on VHF 145.030 MHz, both D-STAR, rigctld
/// `M FM 0` answered RPRT 0 but turned the Sub band to FM (`07 00` + `06`
/// act on the CI-V operating band), and `m` read `FM` from the Sub band while
/// UHF stayed D-STAR. Hamlib sends `26 00` for the IC-9700's current VFO.
///
/// `IC9700BandsModel` (test support) models that radio.
@Suite struct IC9700SelectedBandModeTests {

    private static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    private static func makeRig(satelliteMode: Bool = false) async throws
        -> (RigController, EchoingCIVRadio, IC9700BandsModel) {
        let radio = EchoingCIVRadio()
        let bands = IC9700BandsModel(rejectsSelectedVFOCommands: satelliteMode)
        await radio.setResponder { body, radio in bands.answer(body, radio) }
        let rig = try RigController(radio: .Icom.ic9700(civAddress: nil), transport: radio)
        try await rig.connect()
        return (rig, radio, bands)
    }

    private static func writes(_ radio: EchoingCIVRadio, from start: Int) async -> [String] {
        await radio.wire.dropFirst(start).filter(\.sent).map { hex($0.bytes) }
    }

    @Test func vfoAReadsTheSelectedBandMode() async throws {
        let (rig, radio, _) = try await Self.makeRig()
        let start = await radio.wire.count

        #expect(try await rig.mode(vfo: .a, cached: false) == .dstar)

        let wire = await radio.wire.dropFirst(start).map { Self.hex($0.bytes) }
        #expect(wire == ["fe fe a2 e0 26 00 fd",
                         "fe fe a2 e0 26 00 fd",
                         "fe fe e0 a2 26 00 17 00 01 fd"])
        #expect(await radio.pending.isEmpty)
    }

    /// The bench sequence: `M FM 0`, `m`, `\get_vfo_info Main` / `Sub`,
    /// then `M D-STAR 0`.
    @Test func bridgeModeWriteLandsOnTheSelectedBand() async throws {
        let (rig, radio, bands) = try await Self.makeRig()
        let handler = RigctldCommandHandler(rigController: rig)
        var start = await radio.wire.count

        #expect(await handler.handle(.setMode(mode: "FM", passband: 0)).returnCode == .ok)
        // Hamlib reads the mode (and filter) first, then writes with 0x26.
        #expect(await Self.writes(radio, from: start) == ["fe fe a2 e0 26 00 fd",
                                                          "fe fe a2 e0 26 00 05 00 01 fd"])
        #expect(bands.mainSelected.mode == CIVFrame.ModeCode.fm)
        #expect(bands.subSelected.mode == CIVFrame.ModeCode.dstar, "The Sub band changed mode")

        let m = await handler.handle(.getMode).formatDefault()
        #expect(m.hasPrefix("FM\n"))
        #expect(try await rig.mode(vfo: .main, cached: false) == .fm)
        #expect(try await rig.mode(vfo: .sub, cached: false) == .dstar)

        start = await radio.wire.count
        #expect(await handler.handle(.setMode(mode: "D-STAR", passband: 0)).returnCode == .ok)
        #expect(await Self.writes(radio, from: start) == ["fe fe a2 e0 26 00 fd",
                                                          "fe fe a2 e0 26 00 17 00 01 fd"])
        #expect(bands.mainSelected.mode == CIVFrame.ModeCode.dstar)
        #expect(bands.subSelected.mode == CIVFrame.ModeCode.dstar)
        #expect(await handler.handle(.getMode).formatDefault().hasPrefix("D-STAR\n"))
        #expect(await radio.pending.isEmpty)
    }

    /// The DATA flag travels in the 0x26 frame; no `0x06` or `0x1A 0x06`.
    /// Non-FM modes keep the filter the radio reported (icom.c:2313-2316).
    @Test func dataModeAndFilterTravelInTheSelectedVFOFrame() async throws {
        let (rig, radio, bands) = try await Self.makeRig()
        let start = await radio.wire.count

        try await rig.setMode(.dataUSB, vfo: .a)
        #expect(try await rig.mode(vfo: .a, cached: false) == .dataUSB)
        try await rig.setMode(.fmN, vfo: .a)

        #expect(await Self.writes(radio, from: start) == ["fe fe a2 e0 26 00 fd",
                                                          "fe fe a2 e0 26 00 01 01 01 fd",
                                                          "fe fe a2 e0 26 00 fd",
                                                          "fe fe a2 e0 26 00 fd",
                                                          "fe fe a2 e0 26 00 05 00 02 fd"])
        #expect(bands.mainSelected.filter == 0x02)
        #expect(bands.subSelected.mode == CIVFrame.ModeCode.dstar)
    }

    @Test func vfoBIsTheUnselectedVFO() async throws {
        let (rig, radio, bands) = try await Self.makeRig()
        let start = await radio.wire.count

        try await rig.setMode(.usb, vfo: .b)
        #expect(await Self.writes(radio, from: start) == ["fe fe a2 e0 26 01 fd",
                                                          "fe fe a2 e0 26 01 01 00 01 fd"])
        #expect(bands.mainUnselected.mode == CIVFrame.ModeCode.usb)
        #expect(bands.mainSelected.mode == CIVFrame.ModeCode.dstar)
    }

    @Test func subStillUsesTheSubBand() async throws {
        let (rig, _, bands) = try await Self.makeRig()
        try await rig.setMode(.fm, vfo: .sub)
        #expect(bands.subSelected.mode == CIVFrame.ModeCode.fm)
        #expect(bands.mainSelected.mode == CIVFrame.ModeCode.dstar)
        #expect(try await rig.mode(vfo: .sub, cached: false) == .fm)
        #expect(try await rig.mode(vfo: .a, cached: false) == .dstar)
    }

    /// Satellite mode NAKs 0x26: a read falls back to `07` + `04` for that
    /// call; a write reports the NAK and changes nothing.
    @Test func nakedSelectedVFOModeCommand() async throws {
        let (rig, radio, bands) = try await Self.makeRig(satelliteMode: true)
        let start = await radio.wire.count

        #expect(try await rig.mode(vfo: .a, cached: false) == .dstar)
        #expect(await Self.writes(radio, from: start) == ["fe fe a2 e0 26 00 fd",
                                                          "fe fe a2 e0 07 00 fd",
                                                          "fe fe a2 e0 04 fd"])
        await #expect(throws: RigError.self) { try await rig.setMode(.fm, vfo: .a) }
        #expect(bands.subSelected.mode == CIVFrame.ModeCode.dstar)
        #expect(bands.mainSelected.mode == CIVFrame.ModeCode.dstar)
        #expect(await radio.pending.isEmpty)
    }
}
