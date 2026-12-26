import Foundation
import Testing
@testable import RigControl

/// rigctld `S 1 VFOA` / `S 1 Main` on Icom (RigctldCommandHandler+SplitVFOName).
/// Hamlib `ba5c3640c`, rigctl against the simulators and a CI-V fake
/// (2026-12-25): after `V VFOA`, `S 1 VFOA` selects the other VFO, then
/// `0F 01` (`07 01` on simic7300 / simic705 / simic7100, `07 D1` on
/// simic7600 / simic7610), less Hamlib's frequency read after the select. On
/// the IC-9700 it is `16 5A`, `0F 01` (simic9700). Until wave 5 these
/// answered `RPRT -11` (the IC-7300 case was pinned in SplitSetterParityTests).
@Suite struct IcomReverseSplitTests {

    private let parser = RigctldCommandParser()

    private func make(_ radio: RadioDefinition) async throws
        -> (RigController, RigctldCommandHandler, MockTransport, (([UInt8]) -> Data)) {
        let mock = MockTransport()
        let rig = try RigController(radio: radio, transport: mock)
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let address = await proto.civAddress
        try await rig.connect()
        await mock.reset()
        return (rig, RigctldCommandHandler(rigController: rig), mock,
                { Data([0xFE, 0xFE, address, 0xE0] + $0 + [0xFD]) })
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: parser))
    }

    @Test(arguments: [
        (RadioDefinition.Icom.ic7300(), "S 1 VFOA", UInt8(0x01)), (.Icom.ic705(), "S 1 VFOA", 0x01),
        (.Icom.ic7100(), "S 1 VFOA", 0x01), (.Icom.ic7600(), "S 1 VFOA", 0xD1), (.Icom.ic7610(), "S 1 VFOA", 0xD1),
        (.Icom.ic7600(), "S 1 Main", 0xD1), (.Icom.ic7300(), "S 1 Main", 0x01), (.Icom.ic746PRO(), "S 1 VFOA", 0x01),
    ])
    func reverseSplitSelectsTheOtherVFOThenSplit(radio: RadioDefinition, line: String, select: UInt8) async throws {
        let (_, handler, mock, frame) = try await make(radio)
        #expect(try await run(line, handler).formatDefault() == "RPRT 0\n")
        #expect(await mock.recordedWrites == [frame([0x07, select]), frame([0x0F, 0x01])])
    }

    /// With B already selected there is nothing to select
    /// (`icom.c:6972`, simic7300 `V VFOB` then `S 1 VFOA`).
    @Test func reverseSplitOnVFOBSendsSplitOnly() async throws {
        let (_, handler, mock, frame) = try await make(.Icom.ic7300())
        #expect(try await run("V VFOB", handler).returnCode == .ok)
        await mock.reset()
        #expect(try await run("S 1 VFOA", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame([0x0F, 0x01])])
    }

    /// `s` then reports VFO A as the TX VFO (the other one, B being current).
    @Test func getSplitAfterReverseSplitReportsVFOA() async throws {
        let (_, handler, mock, frame) = try await make(.Icom.ic7300())
        #expect(try await run("S 1 VFOA", handler).returnCode == .ok)
        await mock.setResponse(for: frame([0x0F]), response: Data([0xFE, 0xFE, 0xE0, 0x94, 0x0F, 0x01, 0xFD]))
        #expect(try await run("s", handler).formatDefault() == "1\nVFOA\n")
    }

    /// `S 1 VFOB` is unchanged: no select.
    @Test(arguments: [RadioDefinition.Icom.ic7300(), .Icom.ic7100(), .Icom.ic7600()])
    func forwardSplitSendsSplitOnly(radio: RadioDefinition) async throws {
        let (_, handler, mock, frame) = try await make(radio)
        #expect(try await run("S 1 VFOB", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame([0x0F, 0x01])])
    }

    /// IC-9700: `S 1 VFOA` and `S 1 VFOB` are split on with no select, after
    /// Hamlib's satellite-mode read (`16 5A`, `icom.c:6937-6940`).
    @Test(arguments: ["S 1 VFOA", "S 1 VFOB"])
    func ic9700SplitWithVFOATurnsSplitOn(line: String) async throws {
        let (_, handler, mock, frame) = try await make(.Icom.ic9700())
        #expect(try await run(line, handler).formatDefault() == "RPRT 0\n")
        #expect(await mock.recordedWrites == [frame([0x16, 0x5A]), frame([0x0F, 0x01])])
    }

    /// `S 1 Main` turns satellite mode on (`icom.c:6942-6950`); until
    /// 2026-12-26 it was refused. More in IC9700SatelliteModeTests.
    @Test(arguments: [RadioDefinition.Icom.ic9700(), .Icom.ic9100()])
    func satelliteModeModelsTurnSatelliteModeOnForMainAsTX(radio: RadioDefinition) async throws {
        let (_, handler, mock, frame) = try await make(radio)
        #expect(try await run("S 1 Main", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame([0x16, 0x5A]), frame([0x16, 0x5A, 0x01])])
    }

    @Test(arguments: ["S 1 unknown", "S 1 MEM"])
    func unknownTXTargetsStillChangeNothing(line: String) async throws {
        let (_, handler, mock, _) = try await make(.Icom.ic7300())
        #expect(try await run(line, handler).returnCode != .ok)
        #expect(await mock.recordedWrites.isEmpty)
    }
}
