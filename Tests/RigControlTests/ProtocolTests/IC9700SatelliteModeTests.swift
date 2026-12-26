import Foundation
import Testing
@testable import RigControl

/// IC-9700 satellite mode, as Hamlib `ba5c3640c` (IcomCIVProtocol+SatelliteMode,
/// IcomCIVProtocol+SatelliteModeMode, RigctldCommandHandler+SatelliteSplit).
/// Expected frames are the ones rigctl sent against a stateful CI-V fake
/// (2026-12-26), less Hamlib's extra reads where the source files say so.
@Suite struct IC9700SatelliteModeTests {

    private let parser = RigctldCommandParser()
    private static let address: UInt8 = 0xA2

    private static func frame(_ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private static func reply(_ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }

    /// 435.200 MHz and 145.000 MHz in CI-V BCD.
    private static let uplink: [UInt8] = [0x00, 0x00, 0x20, 0x35, 0x04]
    private static let downlink: [UInt8] = [0x00, 0x00, 0x00, 0x45, 0x01]

    private func make(_ radio: RadioDefinition = .Icom.ic9700(), satelliteMode: UInt8)
        async throws -> (IcomCIVProtocol, RigController, RigctldCommandHandler, MockTransport) {
        let mock = MockTransport()
        let rig = try RigController(radio: radio, transport: mock)
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let read: [UInt8] = radio.model == "IC-910H" ? [0x1A, 0x07] : [0x16, 0x5A]
        let address = await proto.civAddress
        let state = Data([0xFE, 0xFE, 0xE0, address] + read + [satelliteMode, 0xFD])
        await mock.setResponse(for: Data([0xFE, 0xFE, address, 0xE0] + read + [0xFD]), response: state)
        try await rig.connect()
        let readAtConnect = await mock.recordedWrites
        await mock.reset()
        await mock.setResponse(for: Data([0xFE, 0xFE, address, 0xE0] + read + [0xFD]), response: state)
        if radio.model == "IC-9700" { #expect(readAtConnect == [Self.frame([0x16, 0x5A])]) }
        return (proto, rig, RigctldCommandHandler(rigController: rig), mock)
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: parser))
    }

    // MARK: - Connect

    /// Hamlib reads satellite mode at open (`icom.c:1200-1205`).
    @Test(arguments: [UInt8(0x00), 0x01])
    func readsSatelliteModeAtConnect(state: UInt8) async throws {
        let (proto, _, _, _) = try await make(satelliteMode: state)
        #expect(await proto.isSatelliteModeRouting == (state == 0x01))
    }

    // MARK: - VFO selects

    /// A / Main `07 D0`, B / Sub `07 D1` (`ic9700_set_vfo`, `ic9700.c:558-576`).
    @Test(arguments: [("V VFOA", UInt8(0xD0)), ("V Main", 0xD0), ("V VFOB", 0xD1), ("V Sub", 0xD1)])
    func satelliteModeSelectsBands(command: (String, UInt8)) async throws {
        let (_, _, handler, mock) = try await make(satelliteMode: 0x01)
        #expect(try await run(command.0, handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [Self.frame([0x07, command.1])])
    }

    /// Outside satellite mode A / B keep `07 00` / `07 01`.
    @Test func normalModeKeepsABSelects() async throws {
        let (_, _, handler, mock) = try await make(satelliteMode: 0x00)
        #expect(try await run("V VFOB", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [Self.frame([0x07, 0x01])])
    }

    /// `V MainA` ... `V SubB`: band then A / B outside satellite mode (until
    /// 2026-12-26 `RPRT -1`), `RPRT -1` with nothing sent in it.
    @Test(arguments: [("V MainA", [UInt8(0xD0), 0x00], VFO.a), ("V MainB", [0xD0, 0x01], .b),
                      ("V SubA", [0xD1, 0x00], .sub), ("V SubB", [0xD1, 0x01], .sub)])
    func bandVFONames(command: (String, [UInt8], VFO)) async throws {
        let (proto, rig, handler, mock) = try await make(satelliteMode: 0x00)
        #expect(try await run(command.0, handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [Self.frame([0x07, command.1[0]]), Self.frame([0x07, command.1[1]])])
        #expect(await proto.currentVFO == command.2)
        #expect(await rig.lastSelectedVFO() == command.2)

        let (_, _, satHandler, satMock) = try await make(satelliteMode: 0x01)
        #expect(try await run(command.0, satHandler).returnCode == .invalidParam)
        #expect(await satMock.recordedWrites.isEmpty)
    }

    // MARK: - Frequency

    /// `F` writes the selected band with `05`, not `25 00` (Hamlib clears the
    /// targetable flags, `icom.c:1041-1057`; measured `05 00 00 20 35 04`).
    @Test func satelliteModeFrequencyUsesTheSelectedBand() async throws {
        let (_, _, handler, mock) = try await make(satelliteMode: 0x01)
        #expect(try await run("F 435200000", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [Self.frame([0x05] + Self.uplink)])
    }

    /// VFO B is the Sub band: select, read, select Main again.
    @Test func satelliteModeVFOBReadsTheSubBand() async throws {
        let (proto, _, _, mock) = try await make(satelliteMode: 0x01)
        await mock.setResponse(for: Self.frame([0x03]), response: Self.reply([0x03] + Self.uplink))
        #expect(try await proto.getFrequency(vfo: .b) == 435_200_000)
        #expect(await mock.recordedWrites == [Self.frame([0x07, 0xD1]), Self.frame([0x03]), Self.frame([0x07, 0xD0])])
    }

    /// Outside satellite mode the IC-9700 keeps `25 00` / `25 01`.
    @Test func normalModeKeepsSelectedVFOFrequency() async throws {
        let (proto, _, _, mock) = try await make(satelliteMode: 0x00)
        await mock.setResponse(for: Self.frame([0x25, 0x01]), response: Self.reply([0x25, 0x01] + Self.downlink))
        #expect(try await proto.getFrequency(vfo: .b) == 145_000_000)
        #expect(await mock.recordedWrites == [Self.frame([0x25, 0x01])])
    }

    // MARK: - Mode (set bytes kept, IcomCIVProtocol+SatelliteModeMode)

    private static let modeRead = reply([0x26, 0x00, 0x01, 0x00, 0x01])

    /// VFO A / Main: the `26 00` read and write it always sent.
    @Test(arguments: [UInt8(0x00), 0x01])
    func modeOnVFOAKeepsItsBytes(state: UInt8) async throws {
        let (proto, _, _, mock) = try await make(satelliteMode: state)
        await mock.setResponse(for: Self.frame([0x26, 0x00]), response: Self.modeRead)
        try await proto.setMode(.lsb, vfo: .a)
        #expect(await mock.recordedWrites == [Self.frame([0x26, 0x00]), Self.frame([0x26, 0x00, 0x00, 0x00, 0x01])])
    }

    /// VFO B, or anything after `V VFOB` (the Sub band), is refused with no
    /// bytes in satellite mode.
    @Test func modeOnTheSubBandThroughVFOBIsRefused() async throws {
        let (proto, _, handler, mock) = try await make(satelliteMode: 0x01)
        await #expect(throws: RigError.self) { try await proto.setMode(.usb, vfo: .b) }
        #expect(await mock.recordedWrites.isEmpty)
        #expect(try await run("V VFOB", handler).returnCode == .ok)
        await mock.reset()
        #expect(try await run("M USB 0", handler).returnCode == .notSupported)
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// Mode reads in satellite mode take the band path (`04`, `1A 06`).
    @Test func satelliteModeModeReadUsesTheSelectedBand() async throws {
        let (proto, _, _, mock) = try await make(satelliteMode: 0x01)
        await mock.setResponse(for: Self.frame([0x04]), response: Self.reply([0x04, 0x01, 0x01]))
        await mock.setResponse(for: Self.frame([0x1A, 0x06]), response: Self.reply([0x1A, 0x06, 0x00, 0x00]))
        #expect(try await proto.getMode(vfo: .a) == .usb)
        #expect(await mock.recordedWrites == [Self.frame([0x07, 0xD0]), Self.frame([0x04]), Self.frame([0x1A, 0x06])])
    }

    // MARK: - `S` (RigctldCommandHandler+SatelliteSplit)

    struct SplitCase: Sendable, CustomStringConvertible {
        let line: String
        let state: UInt8
        let frames: [[UInt8]]
        let after: Bool
        var description: String { "\(line) sat=\(state)" }
    }

    static let read: [UInt8] = [0x16, 0x5A]
    static let splitCases: [SplitCase] = [
        // Satellite mode off: Main / Sub as TX turns it on and stops.
        SplitCase(line: "S 1 Sub", state: 0x00, frames: [read, [0x16, 0x5A, 0x01]], after: true),
        SplitCase(line: "S 1 Main", state: 0x00, frames: [read, [0x16, 0x5A, 0x01]], after: true),
        SplitCase(line: "S 0 Sub", state: 0x00, frames: [read, [0x16, 0x5A, 0x01]], after: true),
        SplitCase(line: "S 1 VFOB", state: 0x00, frames: [read, [0x0F, 0x01]], after: false),
        SplitCase(line: "S 0 VFOA", state: 0x00, frames: [read, [0x0F, 0x00]], after: false),
        // Satellite mode on.
        SplitCase(line: "S 1 Sub", state: 0x01, frames: [read], after: true),
        SplitCase(line: "S 1 Main", state: 0x01, frames: [read], after: true),
        SplitCase(line: "S 0 Main", state: 0x01, frames: [read, [0x0F, 0x00]], after: true),
        SplitCase(line: "S 1 VFOB", state: 0x01, frames: [read, [0x16, 0x5A, 0x00], [0x0F, 0x01]], after: false),
    ]

    @Test(arguments: splitCases)
    func splitSwitchesSatelliteMode(_ test: SplitCase) async throws {
        let (proto, _, handler, mock) = try await make(satelliteMode: test.state)
        #expect(try await run(test.line, handler).returnCode == .ok)
        #expect(await mock.recordedWrites == test.frames.map(Self.frame))
        #expect(await proto.isSatelliteModeRouting == test.after)
    }

    /// IC-910H: `1A 07`, never cached, so Main / Sub always turn it on and
    /// A / B never turn it off (`ic910.c:146-163`).
    @Test(arguments: [("S 1 Main", [[UInt8(0x1A), 0x07], [0x1A, 0x07, 0x01]]),
                      ("S 0 Sub", [[0x1A, 0x07], [0x1A, 0x07, 0x01]]),
                      ("S 1 VFOB", [[0x1A, 0x07], [0x0F, 0x01]])])
    func ic910HSplitSwitchesSatelliteMode(command: (String, [[UInt8]])) async throws {
        let (_, _, handler, mock) = try await make(.Icom.ic910H(), satelliteMode: 0x01)
        #expect(try await run(command.0, handler).returnCode == .ok)
        let frame = { (body: [UInt8]) in Data([0xFE, 0xFE, 0x60, 0xE0] + body + [0xFD]) }
        #expect(await mock.recordedWrites == command.1.map(frame))
    }
}
