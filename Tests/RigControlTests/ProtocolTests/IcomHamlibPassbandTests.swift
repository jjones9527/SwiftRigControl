import Foundation
import Testing
@testable import RigControl

/// IC-9100 / IC-910H mode set with Hamlib's passband rule
/// (IcomCIVProtocol+HamlibPassband). Expected frames are the ones Hamlib
/// `ba5c3640c` sent (rigctl against a CI-V fake answering `04` with
/// `01 01` and `1A 03` with `28`, 2026-12-25), less its `04` / `1A 03` /
/// `1A 06` reads. Through v1.6.0 both radios sent `06 mm 01` and no `1A 03`.
@Suite struct IcomHamlibPassbandTests {

    private func make(_ radio: RadioDefinition) async throws
        -> (IcomCIVProtocol, MockTransport, (([UInt8]) -> Data)) {
        let mock = MockTransport()
        let proto = try #require(radio.createProtocol(transport: mock) as? IcomCIVProtocol)
        let address = await proto.civAddress
        try await proto.connect()
        await mock.reset()
        return (proto, mock, { Data([0xFE, 0xFE, address, 0xE0] + $0 + [0xFD]) })
    }

    struct Case: Sendable, CustomStringConvertible {
        let mode: Mode
        let passband: Int
        let frames: [[UInt8]]
        var description: String { "\(mode) \(passband)" }
    }

    @Test(arguments: [
        Case(mode: .usb, passband: 0, frames: [[0x06, 0x01], [0x1A, 0x03, 0x28], [0x1A, 0x06, 0x00, 0x00]]),
        // Hamlib skips the last `1A 03 28` here: the width it read was
        // already 2400 (stated divergence; this does not read first).
        Case(mode: .usb, passband: 2400, frames: [
            [0x06, 0x01, 0x02], [0x1A, 0x03, 0x28], [0x1A, 0x06, 0x00, 0x00], [0x1A, 0x03, 0x28]]),
        Case(mode: .usb, passband: 3000, frames: [
            [0x06, 0x01, 0x01], [0x1A, 0x03, 0x34], [0x1A, 0x06, 0x00, 0x00], [0x1A, 0x03, 0x34]]),
        Case(mode: .usb, passband: 1, frames: [[0x06, 0x01, 0x03], [0x1A, 0x03, 0x00], [0x1A, 0x06, 0x00, 0x00]]),
        Case(mode: .cw, passband: 500, frames: [
            [0x06, 0x03, 0x03], [0x1A, 0x03, 0x09], [0x1A, 0x06, 0x00, 0x00], [0x1A, 0x03, 0x09]]),
        Case(mode: .am, passband: 0, frames: [[0x06, 0x02], [0x1A, 0x03, 0x29], [0x1A, 0x06, 0x00, 0x00]]),
        Case(mode: .fm, passband: 0, frames: [[0x06, 0x05], [0x1A, 0x06, 0x00, 0x00]]),
        Case(mode: .rtty, passband: 0, frames: [[0x06, 0x04], [0x1A, 0x03, 0x28], [0x1A, 0x06, 0x00, 0x00]]),
        Case(mode: .dataUSB, passband: 2400, frames: [
            [0x06, 0x01, 0x02], [0x1A, 0x03, 0x28], [0x1A, 0x06, 0x01, 0x01], [0x1A, 0x03, 0x28]]),
        Case(mode: .dataUSB, passband: 0, frames: [[0x06, 0x01], [0x1A, 0x03, 0x28], [0x1A, 0x06, 0x01, 0x01]]),
    ])
    func ic9100(_ test: Case) async throws {
        let (proto, mock, frame) = try await make(.Icom.ic9100())
        try await proto.setMode(test.mode, passband: test.passband, vfo: .a)
        // `07 00` is the VFO A select (and no restore: A is current).
        #expect(await mock.recordedWrites == [frame([0x07, 0x00])] + test.frames.map(frame))
    }

    // `M PKTUSB 2400` on Hamlib: its `1A 06 01 01` carries the filter it read
    // (`01` here, so the bytes agree), and it skips the last `1A 03 28`
    // because the width read was already 2400 (stated divergence).

    @Test(arguments: [
        Case(mode: .usb, passband: 0, frames: [[0x06, 0x01], [0x1A, 0x03, 0x27]]),
        Case(mode: .usb, passband: 2400, frames: [[0x06, 0x01], [0x1A, 0x03, 0x28]]),
        Case(mode: .lsb, passband: 3000, frames: [[0x06, 0x00], [0x1A, 0x03, 0x34]]),
        Case(mode: .cw, passband: 500, frames: [[0x06, 0x03], [0x1A, 0x03, 0x09]]),
        Case(mode: .cw, passband: 0, frames: [[0x06, 0x03], [0x1A, 0x03, 0x27]]),
        Case(mode: .usb, passband: 1, frames: [[0x06, 0x01], [0x1A, 0x03, 0x00]]),
        Case(mode: .fm, passband: 0, frames: [[0x06, 0x05]]),
    ])
    func ic910H(_ test: Case) async throws {
        let (proto, mock, frame) = try await make(.Icom.ic910H())
        try await proto.setMode(test.mode, passband: test.passband, vfo: .a)
        #expect(await mock.recordedWrites == [frame([0x07, 0x00])] + test.frames.map(frame))
    }

    /// `setMode(_:vfo:)` is rigctl `M USB 0`.
    @Test func plainSetModeIsNormalPassband() async throws {
        let (proto, mock, frame) = try await make(.Icom.ic9100())
        try await proto.setMode(.usb, vfo: .a)
        #expect(await mock.recordedWrites == [
            frame([0x07, 0x00]), frame([0x06, 0x01]), frame([0x1A, 0x03, 0x28]), frame([0x1A, 0x06, 0x00, 0x00]),
        ])
    }

    /// A refused `1A 03` is not an error and is not sent again
    /// (`no_1a_03_cmd`, `icom.c:2131-2137`).
    @Test func refusedWidthIsRememberedNotThrown() async throws {
        let (proto, mock, frame) = try await make(.Icom.ic910H())
        await mock.setResponse(for: frame([0x1A, 0x03, 0x27]), response: Data([0xFE, 0xFE, 0xE0, 0x60, 0xFA, 0xFD]))
        try await proto.setMode(.usb, vfo: .a)
        try await proto.setMode(.lsb, vfo: .a)
        #expect(await mock.recordedWrites == [
            frame([0x07, 0x00]), frame([0x06, 0x01]), frame([0x1A, 0x03, 0x27]),
            frame([0x07, 0x00]), frame([0x06, 0x00]),
        ])
    }

    /// Keep-the-filter: no filter byte, no width.
    @Test func unchangedPassbandSendsModeOnly() async throws {
        let (proto, mock, frame) = try await make(.Icom.ic9100())
        try await proto.setMode(.lsb, passband: IcomCIVProtocol.unchangedPassband, vfo: .a)
        #expect(await mock.recordedWrites == [
            frame([0x07, 0x00]), frame([0x06, 0x00]), frame([0x1A, 0x06, 0x00, 0x00]),
        ])
    }

    /// Other Icoms ignore the passband: the IC-7600 keeps `06 01 01` with no
    /// `1A 03` (owner decision for the hardware-verified radios).
    @Test func otherIcomsIgnoreThePassband() async throws {
        let (proto, mock, frame) = try await make(.Icom.ic7600())
        try await proto.setMode(.usb, passband: 2400, vfo: .main)
        let writes = await mock.recordedWrites
        #expect(writes.contains(frame([0x06, 0x01, 0x01])))
        #expect(!writes.contains { $0.count > 5 && $0[4] == 0x1A && $0[5] == 0x03 })
    }

    /// Through `RigController`.
    @Test func rigControllerPassesThePassband() async throws {
        let mock = MockTransport()
        let rig = try RigController(radio: .Icom.ic910H(), transport: mock)
        try await rig.connect()
        await mock.reset()
        try await rig.setMode(.usb, passband: 2400)
        let frame = { (body: [UInt8]) in Data([0xFE, 0xFE, 0x60, 0xE0] + body + [0xFD]) }
        #expect(await mock.recordedWrites == [frame([0x07, 0x00]), frame([0x06, 0x01]), frame([0x1A, 0x03, 0x28])])
    }

    // MARK: - rigctld `M` / `X`

    private func bridge(_ radio: RadioDefinition) async throws
        -> (RigctldCommandHandler, MockTransport, (([UInt8]) -> Data)) {
        let mock = MockTransport()
        let rig = try RigController(radio: radio, transport: mock)
        let address = await (try #require(await rig.rawProtocol as? IcomCIVProtocol)).civAddress
        try await rig.connect()
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock, { Data([0xFE, 0xFE, address, 0xE0] + $0 + [0xFD]) })
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: RigctldCommandParser()))
    }

    /// rigctld `M` passes the passband on the IC-9100: the frames rigctl
    /// sent (above), with no `07` select for a request without a VFO token.
    /// Until this change the bridge dropped the passband (`M USB 3000` sent
    /// `06 01`, `1A 03 28`, `1A 06 00 00`).
    @Test(arguments: [
        ("M USB 0", [[0x06, 0x01], [0x1A, 0x03, 0x28], [0x1A, 0x06, 0x00, 0x00]] as [[UInt8]]),
        ("M USB 3000", [[0x06, 0x01, 0x01], [0x1A, 0x03, 0x34], [0x1A, 0x06, 0x00, 0x00], [0x1A, 0x03, 0x34]]),
        ("M USB 2400", [[0x06, 0x01, 0x02], [0x1A, 0x03, 0x28], [0x1A, 0x06, 0x00, 0x00], [0x1A, 0x03, 0x28]]),
        ("M CW 500", [[0x06, 0x03, 0x03], [0x1A, 0x03, 0x09], [0x1A, 0x06, 0x00, 0x00], [0x1A, 0x03, 0x09]]),
        ("M USB -1", [[0x06, 0x01], [0x1A, 0x06, 0x00, 0x00]]),
    ])
    func bridgeSetModePassesThePassbandOnIC9100(line: String, frames: [[UInt8]]) async throws {
        let (handler, mock, frame) = try await bridge(.Icom.ic9100())
        #expect(try await run(line, handler).returnCode == .ok)
        #expect(await mock.recordedWrites == frames.map(frame))
    }

    /// IC-910H: no filter byte, the width from the passband.
    @Test func bridgeSetModePassesThePassbandOnIC910H() async throws {
        let (handler, mock, frame) = try await bridge(.Icom.ic910H())
        #expect(try await run("M LSB 3000", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame([0x06, 0x00]), frame([0x1A, 0x03, 0x34])])
    }

    /// rigctld `X` writes the TX VFO (Main's VFO B, IcomCIVProtocol+SplitMode)
    /// with the same passband rule.
    @Test func bridgeSplitModePassesThePassbandOnIC9100() async throws {
        let (handler, mock, frame) = try await bridge(.Icom.ic9100())
        #expect(try await run("X USB 3000", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [
            frame([0x07, 0x01]), frame([0x06, 0x01, 0x01]), frame([0x1A, 0x03, 0x34]),
            frame([0x1A, 0x06, 0x00, 0x00]), frame([0x1A, 0x03, 0x34]), frame([0x07, 0x00]),
        ])
    }

    /// Every other radio keeps its bytes: the hardware-verified IC-7600 and
    /// IC-7100 still send their explicit filter byte and no `1A 03`.
    @Test(arguments: [RadioDefinition.Icom.ic7600(), .Icom.ic7100()])
    func bridgeOtherIcomsIgnoreThePassband(radio: RadioDefinition) async throws {
        let (handler, mock, _) = try await bridge(radio)
        #expect(try await run("M USB 0", handler).returnCode == .ok)
        let normal = await mock.recordedWrites
        await mock.reset()
        #expect(try await run("M USB 3000", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == normal)
        #expect(!normal.contains { $0.count > 5 && $0[4] == 0x1A && $0[5] == 0x03 })
    }
}
