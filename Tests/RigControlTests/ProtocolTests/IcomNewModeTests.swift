import Foundation
import Testing
@testable import RigControl

/// The v1.5.0 `Mode` cases (owner decision 2026-12-07) for the 30 rows the
/// refused-row audit left open (`HAMLIB_REFUSED_ROWS_2026-12-07.md`). The
/// receiver and IC-F8101 frames are the ones `rigctl` (Hamlib `8fbfedd`)
/// sent for the same `M` command. Mock-tested only.
@Suite struct IcomNewModeTests {

    private func make(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = await proto.transport as! MockSerialTransport
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock, await proto.civAddress)
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }

    /// Receivers: `06 <mode>`, the code `rigctl` sends. `rigctl` omits the
    /// filter byte for `M <mode> 0`; we send FIL1, as for every other mode on
    /// these receivers (the CI-V `06` filter byte is optional). The bridge
    /// selects the VFO first, as for any `M`, so the mode frame is the last.
    @Test(arguments: [
        (RadioDefinition.Icom.icR30(), "P25", UInt8(0x16), Mode.p25),
        (.Icom.icR30(), "DPMR", 0x18, .dpmr),
        (.Icom.icR30(), "NXDN-VN", 0x19, .nxdnVN),
        (.Icom.icR30(), "NXDN-N", 0x20, .nxdnN),
        (.Icom.icR30(), "DCR", 0x21, .dcr),
        (.Icom.icR8600(), "P25", 0x16, .p25),
        (.Icom.icR8600(), "DCR", 0x21, .dcr),
        (.Icom.icR75(), "AMS", 0x11, .amSync),
        (.Icom.icR9500(), "AMS", 0x11, .amSync),
    ])
    func receiverModesMatchRigctl(radio: RadioDefinition, name: String, code: UInt8, mode: Mode) async throws {
        let (handler, mock, address) = try await make(radio)
        let set = frame(address, [0x06, code, 0x01])
        await mock.setResponse(for: set, response: reply(address, [0xFB]))
        #expect(await handler.handle(.setMode(mode: name, passband: nil)).returnCode == .ok)
        let writes = await mock.recordedWrites
        #expect(writes.last == set, "\(writes.map { $0.map { String(format: "%02X", $0) }.joined(separator: " ") })")
        #expect(radio.capabilities.supportedModes.contains(mode))

        await mock.reset()
        await mock.setResponse(for: frame(address, [0x04]), response: reply(address, [0x04, code, 0x01]))
        #expect(await handler.handle(.getMode).data.first == name)
    }

    /// IC-F8101 DATA profiles: `1A 36 00 <code>`, byte for byte as `rigctl`
    /// sends it.
    @Test(arguments: [
        ("USBD1", UInt8(0x19)), ("USBD2", 0x21), ("USBD3", 0x23),
        ("LSBD1", 0x18), ("LSBD2", 0x20), ("LSBD3", 0x22),
    ])
    func f8101ProfilesMatchRigctl(name: String, code: UInt8) async throws {
        let (handler, mock, address) = try await make(.Icom.icF8101())
        let set = frame(address, [0x1A, 0x36, 0x00, code])
        await mock.setResponse(for: set, response: reply(address, [0xFB]))
        #expect(await handler.handle(.setMode(mode: name, passband: nil)).returnCode == .ok)
        let writes = await mock.recordedWrites
        #expect(writes.last == set, "\(writes.map { $0.map { String(format: "%02X", $0) }.joined(separator: " ") })")

        // D1 reads back as the ordinary DATA mode (PKTUSB / PKTLSB); Hamlib
        // prints USBD1 / LSBD1 for the same radio state. Both parse.
        await mock.reset()
        await mock.setResponse(for: frame(address, [0x1A, 0x34]), response: reply(address, [0x1A, 0x34, 0x00, code]))
        let expected = name.hasSuffix("1") ? (name.hasPrefix("U") ? "PKTUSB" : "PKTLSB") : name
        #expect(await handler.handle(.getMode).data.first == expected)
    }

    /// PSK on the HF flagships: `06 12` / `06 13` with FIL1, then the DATA
    /// flag cleared, as every non-DATA mode on these radios. `rigctl` sends
    /// the VFO-targeted `26` instead (the documented Icom `M` difference).
    @Test(arguments: [RadioDefinition.Icom.ic7600(), .Icom.ic7800(), .Icom.ic7850(), .Icom.ic7851()])
    func pskUsesTheModeByteHamlibUses(radio: RadioDefinition) async throws {
        let (handler, mock, address) = try await make(radio)
        await mock.setResponse(for: frame(address, [0x06, 0x12, 0x01]), response: reply(address, [0xFB]))
        await mock.setResponse(for: frame(address, [0x06, 0x13, 0x01]), response: reply(address, [0xFB]))
        await mock.setResponse(for: frame(address, [0x1A, 0x06, 0x00, 0x00]), response: reply(address, [0xFB]))
        await mock.setResponse(for: frame(address, [0x07, 0x00]), response: reply(address, [0xFB]))
        #expect(await handler.handle(.setMode(mode: "PSK", passband: nil)).returnCode == .ok)
        #expect(await mock.recordedWrites.contains(frame(address, [0x06, 0x12, 0x01])))
        #expect(await handler.handle(.setMode(mode: "PSKR", passband: nil)).returnCode == .ok)
        #expect(await mock.recordedWrites.contains(frame(address, [0x06, 0x13, 0x01])))
        #expect(radio.capabilities.supportedModes.contains(.psk))
    }

    /// The IC-7800 reports `12` / `13` as PKTUSB / PKTLSB (frame.c:999-1012);
    /// the other flagships as PSK / PSKR.
    @Test func ic7800ReadsPSKAsPacket() async throws {
        let rig7800 = try RigController(radio: .Icom.ic7800(), connection: .mock)
        let proto7800 = try #require(await rig7800.rawProtocol as? IcomCIVProtocol)
        #expect(try await proto7800.icomCodeToMode(0x12) == .dataUSB)
        #expect(try await proto7800.icomCodeToMode(0x13) == .dataLSB)
        let rig7600 = try RigController(radio: .Icom.ic7600(), connection: .mock)
        let proto7600 = try #require(await rig7600.rawProtocol as? IcomCIVProtocol)
        #expect(try await proto7600.icomCodeToMode(0x12) == .psk)
        #expect(try await proto7600.icomCodeToMode(0x13) == .pskR)
    }

    /// Review N2 (2026-12-07): the IC-7800 writes PKTUSB / PKTLSB with the
    /// PSK / PSK-R byte and the DATA flag, as `rigctl M PKTUSB 0` does
    /// (`26 01 12 01 01`, frame.c:813-831), so reading PSK (12 → PKTUSB) and
    /// writing it back leaves the radio in PSK. Other radios keep USB / LSB.
    @Test(arguments: [(RadioDefinition.Icom.ic7800(), UInt8(0x12), UInt8(0x13)), (.Icom.ic7600(), 0x01, 0x00)])
    func packetModeRoundTripKeepsPSKOnTheIC7800(radio: RadioDefinition, usbCode: UInt8, lsbCode: UInt8) async throws {
        let (handler, mock, address) = try await make(radio)
        for body: [UInt8] in [[0x06, usbCode, 0x01], [0x06, lsbCode, 0x01], [0x1A, 0x06, 0x01, 0x01], [0x07, 0x00]] {
            await mock.setResponse(for: frame(address, body), response: reply(address, [0xFB]))
        }
        // Read: the radio is in PSK (or USB) with FIL1 and the DATA flag set.
        await mock.setResponse(for: frame(address, [0x04]), response: reply(address, [0x04, usbCode, 0x01]))
        await mock.setResponse(for: frame(address, [0x1A, 0x06]), response: reply(address, [0x1A, 0x06, 0x01, 0x01]))
        let read = await handler.handle(.getMode)
        #expect(read.data.first == "PKTUSB")

        await mock.reset()
        #expect(await handler.handle(.setMode(mode: "PKTUSB", passband: nil)).returnCode == .ok)
        #expect(await handler.handle(.setMode(mode: "PKTLSB", passband: nil)).returnCode == .ok)
        let writes = await mock.recordedWrites
        let hex = writes.map { $0.map { String(format: "%02X", $0) }.joined(separator: " ") }
        #expect(writes.contains(frame(address, [0x06, usbCode, 0x01])), "\(hex)")
        #expect(writes.contains(frame(address, [0x06, lsbCode, 0x01])), "\(hex)")
        #expect(writes.contains(frame(address, [0x1A, 0x06, 0x01, 0x01])), "\(hex)")
    }

    /// The F8101's second and third profiles exist only there.
    @Test func profilesAreRefusedElsewhere() async throws {
        let (handler, mock, _) = try await make(.Icom.ic7300())
        #expect(await handler.handle(.setMode(mode: "USBD2", passband: nil)).returnCode != .ok)
        let writes = await mock.recordedWrites
        #expect(!writes.contains { $0.count > 5 && ($0[4] == 0x06 || $0[4] == 0x1A) }, "\(writes.map { $0.map { String(format: "%02X", $0) }.joined(separator: " ") })")
    }
}
