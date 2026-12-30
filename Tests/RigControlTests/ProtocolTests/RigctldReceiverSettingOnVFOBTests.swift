import Foundation
import Testing
@testable import RigControl

/// Receiver settings on the current VFO B, on Icom-family radios that have
/// no select-and-restore routing (`requiresVFOSelection` false).
///
/// Hamlib `ba5c3640c` sends `set_ts`, `set_ctcss_tone`, `set_dcs_code`,
/// `set_rptr_shift` and `set_rptr_offs` for `RIG_VFO_CURR` or the current
/// VFO straight to the backend (`rig.c:7123` `rig_set_ts`, `rig.c:5141`,
/// `tones.c:122`), which writes one frame with no `07` before or after.
/// The 2026-12-26 refused-rows run caught these radios answering RPRT -11
/// after the harness's earlier `V VFOB`: the reachability check refused
/// receiver B even when it was the selected VFO. The expected frames are the
/// ones `rigctl` wrote in that run (`Scripts/hamlib-refused-rows.py`).
@Suite struct RigctldReceiverSettingOnVFOBTests {

    private let parser = RigctldCommandParser()

    private static let radios: [(String, RadioDefinition)] = [
        ("IC-7000", .Icom.ic7000()), ("IC-703", .Icom.ic703()), ("IC-718", .Icom.ic718()),
        ("IC-7200", .Icom.ic7200()), ("IC-7410", .Icom.ic7410()), ("IC-R7100", .Icom.icR7100()),
        ("IC-R75", .Icom.icR75()), ("ID-51", .Icom.id51()), ("ID-52", .Icom.id52()),
        ("ID-52 PLUS", .Icom.id52Plus()), ("G90", .Xiegu.g90), ("X6100", .Xiegu.x6100),
        ("X6200", .Xiegu.x6200),
    ]

    private static let ts = "N 5000", tone = "C 885", dcs = "D 23", shift = "R +", offs = "O 600000"
    private static let bodies: [String: String] = [
        tone: "1B 00 00 08 85", dcs: "1B 02 00 00 23", shift: "0F 12", offs: "0D 00 60 00",
    ]

    /// (radio, rigctld line, CI-V body Hamlib writes, as hex).
    static let rows: [(String, String, String)] = {
        var rows: [(String, String, String)] = [
            ("IC-7000", ts, "10 03"), ("IC-703", ts, "10 03"), ("IC-718", ts, "10 01"),
            ("IC-7200", ts, "10 03"), ("IC-7410", ts, "10 03"), ("IC-R7100", ts, "10 02"),
            ("IC-R75", ts, "10 03"),
        ]
        let toneRows: [(String, [String])] = [
            ("IC-7000", [tone, dcs, shift, offs]), ("IC-703", [shift, offs]),
            ("IC-7410", [tone, shift, offs]),
            ("ID-51", [tone, dcs, shift, offs]), ("ID-52", [tone, dcs, shift, offs]),
            ("ID-52 PLUS", [tone, dcs, shift, offs]),
            ("G90", [tone, dcs, shift, offs]), ("X6100", [tone, dcs, shift, offs]),
            ("X6200", [tone, dcs, shift, offs]),
        ]
        for (radio, lines) in toneRows {
            for line in lines { rows.append((radio, line, bodies[line]!)) }
        }
        for radio in ["G90", "X6100", "X6200"] { rows.append((radio, ts, "10 03")) }
        return rows
    }()

    private func makeIcom(_ name: String) async throws
        -> (RigController, RigctldCommandHandler, MockSerialTransport, UInt8) {
        let radio = try #require(Self.radios.first { $0.0 == name }?.1)
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        return (rig, RigctldCommandHandler(rigController: rig), mock, await proto.civAddress)
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try parser.parse(line))
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD])
    }

    @Test("All 43 Icom-family rows: one frame on the current VFO B", arguments: rows)
    func writesOnTheSelectedVFOB(row: (String, String, String)) async throws {
        let (_, handler, mock, address) = try await makeIcom(row.0)
        #expect(try await run("V VFOB", handler).returnCode == .ok)
        await mock.reset()

        #expect(try await run(row.1, handler).returnCode == .ok)
        let body = row.2.split(separator: " ").map { UInt8($0, radix: 16)! }
        #expect(await mock.recordedWrites == [frame(address, body)])
    }

    @Test func rowCountMatchesTheRefusedRowsRun() {
        #expect(Self.rows.count == 43)
    }

    /// Receiver B while A is selected is selected, written and A selected
    /// again (decided 2026-12-28, #16; Hamlib `rig_set_ts`,
    /// `rig.c:7130-7139`). Was refused before any I/O through wave 8.
    @Test func explicitVFOBWhileOnVFOASelectsBAndRestoresA() async throws {
        let (rig, handler, mock, address) = try await makeIcom("IC-7000")
        #expect(try await run("N VFOB 5000", handler).returnCode == .ok)
        try await rig.setReceiverSetting(.tuningStep, value: 5000, vfo: .b)
        let routedWrite = [
            frame(address, [0x07, 0x01]), frame(address, [0x10, 0x03]), frame(address, [0x07, 0x00]),
        ]
        #expect(await mock.recordedWrites == routedWrite + routedWrite)
    }

    /// The library API reaches the selected VFO B the same way.
    @Test func libraryCallOnSelectedVFOBWritesOneFrame() async throws {
        let (rig, _, mock, address) = try await makeIcom("ID-51")
        try await rig.selectVFO(.b)
        await mock.reset()

        try await rig.setReceiverSetting(.ctcssTone, value: 885, vfo: .b)
        #expect(await mock.recordedWrites == [frame(address, [0x1B, 0x00, 0x00, 0x08, 0x85])])
    }

    /// `None` is a VFO name and also the simplex shift. Bench 2026-12-30 on
    /// the ID-51: `R None` answered RPRT -1 (taken as a VFO with no shift).
    @Test(arguments: ["R None", "\\set_rptr_shift None"])
    func shiftNoneWithoutAVFOIsTheShift(line: String) throws {
        let request = try RigctldRequest.parse(line, parser: RigctldCommandParser())
        #expect(request.vfo == nil)
        #expect(request.arguments == ["None"])
        #expect(request.command == .setReceiverSetting(.repeaterShift, value: 0, vfo: .a))
        let targeted = try RigctldRequest.parse("R VFOB None", parser: RigctldCommandParser())
        #expect(targeted.vfo == "VFOB")
        #expect(targeted.command == .setReceiverSetting(.repeaterShift, value: 0, vfo: .b))
    }
}
