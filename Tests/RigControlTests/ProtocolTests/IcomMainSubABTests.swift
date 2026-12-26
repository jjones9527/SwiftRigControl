import Foundation
import Testing
@testable import RigControl

/// IC-9100 / IC-910H: the VFO cases are VFO A / B on the selected band, as
/// Hamlib names them (IcomCIVProtocol+DualVFO). Measured with rigctl
/// against `simic9100` / `simic910` at Hamlib `ba5c3640c` (2026-12-25):
/// `V Main` and `V VFOA` send `07 00`, `V Sub` and `V VFOB` send `07 01`,
/// `V SubA` sends `07 D1`, `07 00`, `V MainB` sends `07 D0`, `07 01`.
/// Through v1.6.0, `V Main` / `V Sub` sent `07 D0` / `07 D1`.
@Suite struct IcomMainSubABTests {

    private let parser = RigctldCommandParser()

    private func make(_ radio: RadioDefinition) async throws
        -> (IcomCIVProtocol, RigctldCommandHandler, MockTransport, (([UInt8]) -> Data)) {
        let mock = MockTransport()
        let rig = try RigController(radio: radio, transport: mock)
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let address = await proto.civAddress
        let frame = { (body: [UInt8]) in Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
        try await rig.connect()
        await mock.reset()
        return (proto, RigctldCommandHandler(rigController: rig), mock, frame)
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: parser))
    }

    @Test(arguments: [RadioDefinition.Icom.ic9100(), .Icom.ic910H()],
          [("V Main", UInt8(0x00)), ("V VFOA", 0x00), ("V Sub", 0x01), ("V VFOB", 0x01)])
    func bridgeSelectsVFOAB(radio: RadioDefinition, command: (String, UInt8)) async throws {
        let (_, handler, mock, frame) = try await make(radio)
        #expect(try await run(command.0, handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame([0x07, command.1])])
    }

    @Test(arguments: [RadioDefinition.Icom.ic9100(), .Icom.ic910H()])
    func selectVFOMapsMainSubToAB(radio: RadioDefinition) async throws {
        let (proto, _, mock, frame) = try await make(radio)
        for vfo in [VFO.main, .a, .sub, .b] { try await proto.selectVFO(vfo) }
        #expect(await mock.recordedWrites == [
            frame([0x07, 0x00]), frame([0x07, 0x00]), frame([0x07, 0x01]), frame([0x07, 0x01]),
        ])
    }

    /// Hamlib `V SubA` / `V MainB`. Through v1.6.0 the second frame was
    /// `07 D0` / `07 D1` (the A / B case went through the Main/Sub mapping).
    @Test(arguments: [RadioDefinition.Icom.ic9100(), .Icom.ic910H()])
    func selectBandVFOSendsBandThenAB(radio: RadioDefinition) async throws {
        let (proto, _, mock, frame) = try await make(radio)
        try await proto.selectBandVFO(band: .sub, vfo: .a)
        try await proto.selectBandVFO(band: .main, vfo: .b)
        #expect(await mock.recordedWrites == [
            frame([0x07, 0xD1]), frame([0x07, 0x00]), frame([0x07, 0xD0]), frame([0x07, 0x01]),
        ])
    }

    /// A band select alone keeps the remembered A / B: a read of the other
    /// VFO restores it with an A / B select, never a band select.
    @Test func selectBandKeepsABForRestore() async throws {
        let (proto, _, mock, frame) = try await make(.Icom.ic9100())
        try await proto.selectBandVFO(band: .main, vfo: .b)
        try await proto.selectBand(.sub)
        await mock.reset()
        await mock.setResponse(
            for: frame([0x03]),
            response: Data([0xFE, 0xFE, 0xE0, 0x7C, 0x03, 0x00, 0x00, 0x08, 0x14, 0x00, 0xFD]))

        _ = try await proto.getFrequency(vfo: .a)
        #expect(await mock.recordedWrites == [frame([0x07, 0x00]), frame([0x03]), frame([0x07, 0x01])])
    }

    /// `S 1 VFOA` turns split on (`0F 01`), Main or Sub selected. Hamlib
    /// `ba5c3640c` sends a satellite-mode read (`16 5A`; `1A 07` on the
    /// IC-910H) then `0F 01`, as we do since 2026-12-26 (the read only until
    /// then). Until wave 4 the bridge answered `RPRT -11`.
    @Test(arguments: [RadioDefinition.Icom.ic9100(), .Icom.ic910H()], ["V Main", "V Sub"])
    func splitWithVFOATurnsSplitOn(radio: RadioDefinition, selection: String) async throws {
        let (proto, handler, mock, frame) = try await make(radio)
        #expect(try await run(selection, handler).returnCode == .ok)
        await mock.reset()
        #expect(try await run("S 1 VFOA", handler).returnCode == .ok)
        let read: [UInt8] = await proto.radioModel == .ic910h ? [0x1A, 0x07] : [0x16, 0x5A]
        #expect(await mock.recordedWrites == [frame(read), frame([0x0F, 0x01])])
    }

    /// rigctld `V MainA` ... `V SubB` select the band, then A / B, as
    /// rigctl against `simic9100` / `simic910` (`ic9700.c:594-645`,
    /// `ba5c3640c`). Until this change the bridge answered `RPRT -1`.
    @Test(arguments: [RadioDefinition.Icom.ic9100(), .Icom.ic910H()],
          [("V MainA", [UInt8(0xD0), 0x00]), ("V MainB", [0xD0, 0x01]),
           ("V SubA", [0xD1, 0x00]), ("V SubB", [0xD1, 0x01])])
    func bridgeSelectsBandThenAB(radio: RadioDefinition, command: (String, [UInt8])) async throws {
        let (proto, handler, mock, frame) = try await make(radio)
        #expect(try await run(command.0, handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame([0x07, command.1[0]]), frame([0x07, command.1[1]])])
        #expect(await proto.currentVFO == (command.1[1] == 0x00 ? .a : .b))
    }

    /// Radios without per-band A / B keep `RPRT -1` and send nothing (the
    /// IC-9700: IC9700SatelliteModeTests).
    @Test(arguments: [RadioDefinition.Icom.ic7600(), .Icom.ic7100(), .Icom.ic7300()],
          ["V MainA", "V SubB"])
    func otherRadiosRefuseBandVFONames(radio: RadioDefinition, line: String) async throws {
        let (_, handler, mock, _) = try await make(radio)
        #expect(try await run(line, handler).returnCode == .invalidParam)
        #expect(await mock.recordedWrites.isEmpty)
    }
}
