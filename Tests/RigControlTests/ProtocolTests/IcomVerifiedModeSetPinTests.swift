import Foundation
import Testing
@testable import RigControl

/// Pins the mode-set bytes of the hardware-verified Icoms (IC-7100, IC-7600,
/// IC-9700 outside satellite mode, ID-51) through `RigController.setMode` and
/// the rigctld bridge's `M`, so the IC-9700 satellite-mode mode set
/// (IcomCIVProtocol+SatelliteModeMode, 2026-12-28) cannot move them. Every
/// expected frame was recorded from the code before that change (commit
/// `6e0a3e5`) and is unchanged after it, except the ID-51 `.b` / `.sub` cases:
/// with Main selected those wrote the selected VFO, and since the 2026-12-28
/// select-routing fix (IcomCIVProtocol+VFORestore, owner decision) they select
/// Sub (`07 D1`), write the same mode frame, and select Main again (`07 D0`).
/// Mock ACKs; `26` reads answer USB FIL1.
@Suite struct IcomVerifiedModeSetPinTests {

    struct Case: Sendable, CustomStringConvertible {
        let radio: String
        let vfo: VFO
        let mode: Mode
        /// Frame bodies, without `FE FE`, the addresses and `FD`.
        let frames: [String]
        init(_ radio: String, _ vfo: VFO, _ mode: Mode, _ frames: [String]) {
            (self.radio, self.vfo, self.mode, self.frames) = (radio, vfo, mode, frames)
        }
        var description: String { "\(radio) \(vfo) \(mode)" }
    }

    private static func definition(_ name: String) -> RadioDefinition {
        switch name {
        case "IC-7100": return .Icom.ic7100()
        case "IC-7600": return .Icom.ic7600()
        case "ID-51": return .Icom.id51()
        default: return .Icom.ic9700()
        }
    }

    private static func bodies(_ writes: [Data]) -> [String] {
        writes.map { $0.dropFirst(4).dropLast().map { String(format: "%02x", $0) }.joined(separator: " ") }
    }

    /// Connects with satellite mode off (IC-9700), answering the `26` reads
    /// with USB FIL1 and everything else with the mock's ACK.
    private func make(_ name: String) async throws -> (RigController, MockTransport) {
        let mock = MockTransport()
        let rig = try RigController(radio: Self.definition(name), transport: mock)
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let address = await proto.civAddress
        let answer = {
            let frame = { (body: [UInt8]) in Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
            let reply = { (body: [UInt8]) in Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }
            await mock.setResponse(for: frame([0x16, 0x5A]), response: reply([0x16, 0x5A, 0x00]))
            for number: UInt8 in [0x00, 0x01] {
                await mock.setResponse(for: frame([0x26, number]), response: reply([0x26, number, 0x01, 0x00, 0x01]))
            }
        }
        await answer()
        try await rig.connect()
        await mock.reset()
        await answer()
        return (rig, mock)
    }

    @Test(arguments: cases)
    func libraryModeSetBytesAreUnchanged(_ test: Case) async throws {
        let (rig, mock) = try await make(test.radio)
        try await rig.setMode(test.mode, vfo: test.vfo)
        #expect(Self.bodies(await mock.recordedWrites) == test.frames)
    }

    /// The bridge's `M` on the IC-9700 outside satellite mode, with and
    /// without a passband and after `V VFOB`: the passband is not used.
    @Test(arguments: [
        (["M USB 0"], ["26 00", "26 00 01 00 01"]),
        (["M USB 2400"], ["26 00", "26 00 01 00 01"]),
        (["M PKTUSB 0"], ["26 00", "26 00 01 01 01"]),
        (["V VFOB", "M LSB 0"], ["07 01", "26 00", "26 00 00 00 01"]),
        (["V Sub", "M FM 0"], ["07 d1", "06 05", "1a 06 00 00"]),
    ])
    func bridgeModeSetBytesAreUnchanged(_ test: ([String], [String])) async throws {
        let (rig, mock) = try await make("IC-9700")
        let handler = RigctldCommandHandler(rigController: rig)
        let parser = RigctldCommandParser()
        for line in test.0 {
            #expect(await handler.handle(try RigctldRequest.parse(line, parser: parser)).returnCode == .ok)
        }
        #expect(Self.bodies(await mock.recordedWrites) == test.1)
    }

    static let cases: [Case] = [
        Case("IC-7100", .a, .am, ["07 00", "06 02", "1a 06 00 00"]),
        Case("IC-7100", .a, .cw, ["07 00", "06 03", "1a 06 00 00"]),
        Case("IC-7100", .a, .dataUSB, ["07 00", "06 01", "1a 06 01 01"]),
        Case("IC-7100", .a, .fm, ["07 00", "06 05", "1a 06 00 00"]),
        Case("IC-7100", .a, .lsb, ["07 00", "06 00", "1a 06 00 00"]),
        Case("IC-7100", .a, .usb, ["07 00", "06 01", "1a 06 00 00"]),
        Case("IC-7100", .b, .am, ["07 01", "06 02", "1a 06 00 00", "07 00"]),
        Case("IC-7100", .b, .cw, ["07 01", "06 03", "1a 06 00 00", "07 00"]),
        Case("IC-7100", .b, .dataUSB, ["07 01", "06 01", "1a 06 01 01", "07 00"]),
        Case("IC-7100", .b, .fm, ["07 01", "06 05", "1a 06 00 00", "07 00"]),
        Case("IC-7100", .b, .lsb, ["07 01", "06 00", "1a 06 00 00", "07 00"]),
        Case("IC-7100", .b, .usb, ["07 01", "06 01", "1a 06 00 00", "07 00"]),
        Case("IC-7100", .main, .am, ["07 00", "06 02", "1a 06 00 00"]),
        Case("IC-7100", .main, .cw, ["07 00", "06 03", "1a 06 00 00"]),
        Case("IC-7100", .main, .dataUSB, ["07 00", "06 01", "1a 06 01 01"]),
        Case("IC-7100", .main, .fm, ["07 00", "06 05", "1a 06 00 00"]),
        Case("IC-7100", .main, .lsb, ["07 00", "06 00", "1a 06 00 00"]),
        Case("IC-7100", .main, .usb, ["07 00", "06 01", "1a 06 00 00"]),
        Case("IC-7100", .sub, .am, ["07 01", "06 02", "1a 06 00 00", "07 00"]),
        Case("IC-7100", .sub, .cw, ["07 01", "06 03", "1a 06 00 00", "07 00"]),
        Case("IC-7100", .sub, .dataUSB, ["07 01", "06 01", "1a 06 01 01", "07 00"]),
        Case("IC-7100", .sub, .fm, ["07 01", "06 05", "1a 06 00 00", "07 00"]),
        Case("IC-7100", .sub, .lsb, ["07 01", "06 00", "1a 06 00 00", "07 00"]),
        Case("IC-7100", .sub, .usb, ["07 01", "06 01", "1a 06 00 00", "07 00"]),
        Case("IC-7600", .a, .am, ["07 d0", "06 02 01", "1a 06 00 00"]),
        Case("IC-7600", .a, .cw, ["07 d0", "06 03 01", "1a 06 00 00"]),
        Case("IC-7600", .a, .dataUSB, ["07 d0", "06 01 01", "1a 06 01 01"]),
        Case("IC-7600", .a, .fm, ["07 d0", "06 05 01", "1a 06 00 00"]),
        Case("IC-7600", .a, .lsb, ["07 d0", "06 00 01", "1a 06 00 00"]),
        Case("IC-7600", .a, .usb, ["07 d0", "06 01 01", "1a 06 00 00"]),
        Case("IC-7600", .b, .am, ["07 d1", "06 02 01", "1a 06 00 00", "07 d0"]),
        Case("IC-7600", .b, .cw, ["07 d1", "06 03 01", "1a 06 00 00", "07 d0"]),
        Case("IC-7600", .b, .dataUSB, ["07 d1", "06 01 01", "1a 06 01 01", "07 d0"]),
        Case("IC-7600", .b, .fm, ["07 d1", "06 05 01", "1a 06 00 00", "07 d0"]),
        Case("IC-7600", .b, .lsb, ["07 d1", "06 00 01", "1a 06 00 00", "07 d0"]),
        Case("IC-7600", .b, .usb, ["07 d1", "06 01 01", "1a 06 00 00", "07 d0"]),
        Case("IC-7600", .main, .am, ["07 d0", "06 02 01", "1a 06 00 00"]),
        Case("IC-7600", .main, .cw, ["07 d0", "06 03 01", "1a 06 00 00"]),
        Case("IC-7600", .main, .dataUSB, ["07 d0", "06 01 01", "1a 06 01 01"]),
        Case("IC-7600", .main, .fm, ["07 d0", "06 05 01", "1a 06 00 00"]),
        Case("IC-7600", .main, .lsb, ["07 d0", "06 00 01", "1a 06 00 00"]),
        Case("IC-7600", .main, .usb, ["07 d0", "06 01 01", "1a 06 00 00"]),
        Case("IC-7600", .sub, .am, ["07 d1", "06 02 01", "1a 06 00 00", "07 d0"]),
        Case("IC-7600", .sub, .cw, ["07 d1", "06 03 01", "1a 06 00 00", "07 d0"]),
        Case("IC-7600", .sub, .dataUSB, ["07 d1", "06 01 01", "1a 06 01 01", "07 d0"]),
        Case("IC-7600", .sub, .fm, ["07 d1", "06 05 01", "1a 06 00 00", "07 d0"]),
        Case("IC-7600", .sub, .lsb, ["07 d1", "06 00 01", "1a 06 00 00", "07 d0"]),
        Case("IC-7600", .sub, .usb, ["07 d1", "06 01 01", "1a 06 00 00", "07 d0"]),
        Case("IC-9700", .a, .am, ["26 00", "26 00 02 00 01"]),
        Case("IC-9700", .a, .cw, ["26 00", "26 00 03 00 01"]),
        Case("IC-9700", .a, .dataUSB, ["26 00", "26 00 01 01 01"]),
        Case("IC-9700", .a, .fm, ["26 00", "26 00 05 00 01"]),
        Case("IC-9700", .a, .lsb, ["26 00", "26 00 00 00 01"]),
        Case("IC-9700", .a, .usb, ["26 00", "26 00 01 00 01"]),
        Case("IC-9700", .b, .am, ["26 01", "26 01 02 00 01"]),
        Case("IC-9700", .b, .cw, ["26 01", "26 01 03 00 01"]),
        Case("IC-9700", .b, .dataUSB, ["26 01", "26 01 01 01 01"]),
        Case("IC-9700", .b, .fm, ["26 01", "26 01 05 00 01"]),
        Case("IC-9700", .b, .lsb, ["26 01", "26 01 00 00 01"]),
        Case("IC-9700", .b, .usb, ["26 01", "26 01 01 00 01"]),
        Case("IC-9700", .main, .am, ["07 d0", "06 02", "1a 06 00 00"]),
        Case("IC-9700", .main, .cw, ["07 d0", "06 03", "1a 06 00 00"]),
        Case("IC-9700", .main, .dataUSB, ["07 d0", "06 01", "1a 06 01 01"]),
        Case("IC-9700", .main, .fm, ["07 d0", "06 05", "1a 06 00 00"]),
        Case("IC-9700", .main, .lsb, ["07 d0", "06 00", "1a 06 00 00"]),
        Case("IC-9700", .main, .usb, ["07 d0", "06 01", "1a 06 00 00"]),
        Case("IC-9700", .sub, .am, ["07 d1", "06 02", "1a 06 00 00", "07 d0"]),
        Case("IC-9700", .sub, .cw, ["07 d1", "06 03", "1a 06 00 00", "07 d0"]),
        Case("IC-9700", .sub, .dataUSB, ["07 d1", "06 01", "1a 06 01 01", "07 d0"]),
        Case("IC-9700", .sub, .fm, ["07 d1", "06 05", "1a 06 00 00", "07 d0"]),
        Case("IC-9700", .sub, .lsb, ["07 d1", "06 00", "1a 06 00 00", "07 d0"]),
        Case("IC-9700", .sub, .usb, ["07 d1", "06 01", "1a 06 00 00", "07 d0"]),
        Case("ID-51", .a, .am, ["06 02 01"]),
        Case("ID-51", .a, .cw, ["06 03 01"]),
        Case("ID-51", .a, .dataUSB, ["06 01 00"]),
        Case("ID-51", .a, .fm, ["06 05 01"]),
        Case("ID-51", .a, .lsb, ["06 00 01"]),
        Case("ID-51", .a, .usb, ["06 01 01"]),
        Case("ID-51", .b, .am, ["07 d1", "06 02 01", "07 d0"]),
        Case("ID-51", .b, .cw, ["07 d1", "06 03 01", "07 d0"]),
        Case("ID-51", .b, .dataUSB, ["07 d1", "06 01 00", "07 d0"]),
        Case("ID-51", .b, .fm, ["07 d1", "06 05 01", "07 d0"]),
        Case("ID-51", .b, .lsb, ["07 d1", "06 00 01", "07 d0"]),
        Case("ID-51", .b, .usb, ["07 d1", "06 01 01", "07 d0"]),
        Case("ID-51", .main, .am, ["06 02 01"]),
        Case("ID-51", .main, .cw, ["06 03 01"]),
        Case("ID-51", .main, .dataUSB, ["06 01 00"]),
        Case("ID-51", .main, .fm, ["06 05 01"]),
        Case("ID-51", .main, .lsb, ["06 00 01"]),
        Case("ID-51", .main, .usb, ["06 01 01"]),
        Case("ID-51", .sub, .am, ["07 d1", "06 02 01", "07 d0"]),
        Case("ID-51", .sub, .cw, ["07 d1", "06 03 01", "07 d0"]),
        Case("ID-51", .sub, .dataUSB, ["07 d1", "06 01 00", "07 d0"]),
        Case("ID-51", .sub, .fm, ["07 d1", "06 05 01", "07 d0"]),
        Case("ID-51", .sub, .lsb, ["07 d1", "06 00 01", "07 d0"]),
        Case("ID-51", .sub, .usb, ["07 d1", "06 01 01", "07 d0"]),
    ]
}
