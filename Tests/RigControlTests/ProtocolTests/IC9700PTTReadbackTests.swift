import Foundation
import Testing
@testable import RigControl

/// The IC-9700 bench failure of 2026-12-09: `IC9700HardwareTests.pttControl`
/// read PTT on right after `setPTT(false)` although the radio had unkeyed.
///
/// These run the hardware test's exact sequence against a byte-stream radio
/// that echoes every command (CI-V USB Echo Back on), so a reply the library
/// failed to read would surface as a stale answer to a later command. On a
/// radio that answers each command once, the library pairs every reply with
/// its command and leaves nothing queued. `IC9700PTTReadbackDiagnostic` is the
/// matching bench check.
@Suite struct IC9700PTTReadbackTests {

    private static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    /// - Parameter broadcasts: the radio also sends transceive frames (to
    ///   0x00) after each PTT command, as with CI-V Transceive on.
    @Test(arguments: [false, true])
    func unkeyThenReadReportsOff(broadcasts: Bool) async throws {
        let radio = EchoingCIVRadio()
        if broadcasts {
            await radio.setUnsolicitedAfter { frame, _ in
                guard frame.count == 8, frame[4] == 0x1C, frame[5] == 0x00 else { return [] }
                return [[0xFE, 0xFE, 0x00, 0xA2, 0x1C, 0x00, frame[6], 0xFD],
                        [0xFE, 0xFE, 0x00, 0xA2, 0x00, 0x00, 0x00, 0x50, 0x45, 0x01, 0xFD]]
            }
        }
        let rig = try RigController(radio: .Icom.ic9700(civAddress: nil), transport: radio)
        try await rig.connect()

        // HardwareTestHelpers.RadioState.save, then pttControl.
        _ = try await rig.frequency(vfo: .a, cached: false)
        _ = try await rig.mode(vfo: .a, cached: false)
        _ = try? await rig.power()
        _ = try await rig.power()
        _ = try await rig.mode(vfo: .a, cached: false)
        try await rig.setPower(5)
        try await rig.setMode(.fm, vfo: .a)
        try await rig.setPTT(true)
        let on = try await rig.isPTTEnabled()
        try await rig.setPTT(false)
        let off = try await rig.isPTTEnabled()

        let wire = await radio.wire
        #expect(on)
        #expect(!off)
        #expect(await radio.pending.isEmpty, "A frame was left unread")
        // The last write is the read after the unkey; the last frame read is
        // its answer, PTT=0.
        #expect(wire.last(where: \.sent).map { Self.hex($0.bytes) } == "fe fe a2 e0 1c 00 fd")
        #expect(wire.last.map { Self.hex($0.bytes) } == "fe fe e0 a2 1c 00 00 fd")
    }
}
