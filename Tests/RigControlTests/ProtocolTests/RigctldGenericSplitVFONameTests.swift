import Foundation
import Testing
@testable import RigControl

/// `s` on the generic path reports the TX VFO each Hamlib backend's
/// get_split_vfo reports (RigctldCommandHandler+SplitVFOName). Mock-tested.
@Suite struct RigctldGenericSplitVFONameTests {

    private func icom(_ radio: RadioDefinition, selected: UInt8?, split: UInt8) async throws -> RigctldCommandHandler {
        let mock = MockTransport()
        let rig = try RigController(radio: radio, transport: mock)
        let address = await (try #require(await rig.rawProtocol as? IcomCIVProtocol)).civAddress
        let frame = { (body: [UInt8]) in Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
        if let selected {
            await mock.setResponse(for: frame([0x07, 0xD2]), response: Data([0xFE, 0xFE, 0xE0, address, 0x07, 0xD2, selected, 0xFD]))
        }
        try await rig.connect()
        await mock.reset()
        await mock.setResponse(for: frame([0x0F]), response: Data([0xFE, 0xFE, 0xE0, address, 0x0F, split, 0xFD]))
        return RigctldCommandHandler(rigController: rig)
    }

    /// icom_get_split_vfos_from_snapshot (icom.c:5888-5975 at ba5c3640c):
    /// split off reports the current VFO, split on the other one.
    @Test(arguments: [(UInt8(0x00), UInt8(0x00), "0\nMain\n"), (0x00, 0x01, "1\nSub\n"),
                      (0x01, 0x00, "0\nSub\n"), (0x01, 0x01, "1\nMain\n")])
    func ic7600ReportsFromTheSelectedReceiver(fixture: (UInt8, UInt8, String)) async throws {
        let handler = try await icom(.Icom.ic7600(), selected: fixture.0, split: fixture.1)
        #expect(await handler.handle(.getSplitVFO).formatDefault() == fixture.2)
    }

    /// The IC-7100 on VFO A answers as before.
    @Test func ic7100OnVFOAIsUnchanged() async throws {
        #expect(await (try await icom(.Icom.ic7100(), selected: nil, split: 0x01)).handle(.getSplitVFO).formatDefault() == "1\nVFOB\n")
        #expect(await (try await icom(.Icom.ic7100(), selected: nil, split: 0x00)).handle(.getSplitVFO).formatDefault() == "0\nVFOA\n")
    }

    /// The X6100 has no get_split_vfo in Hamlib (xiegu.c:710): cache only,
    /// so the literal stays.
    @Test func x6100KeepsTheLiteral() async throws {
        let rig = try RigController(radio: .Xiegu.x6100, connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.genericSplitTXVFOName(enabled: true) == "VFOB")
        #expect(await handler.genericSplitTXVFOName(enabled: false) == "VFOA")
    }

    /// ft847_get_split_vfo always reports Sub (ft847.c:1528).
    @Test func ft847ReportsSub() async throws {
        let rig = try RigController(radio: .Yaesu.ft847, connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.genericSplitTXVFOName(enabled: true) == "Sub")
        #expect(await handler.genericSplitTXVFOName(enabled: false) == "Sub")
    }

    /// ft817_get_split_vfo reports VFOA in receive (ft817.c:1032).
    @Test func ft817ReportsVFOAInReceive() async throws {
        let rig = try RigController(radio: .Yaesu.ft817, connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.genericSplitTXVFOName(enabled: true) == "VFOA")
    }

    /// tt538_get_split_vfo always reports VFOA (jupiter.c:514).
    @Test func jupiterReportsVFOA() async throws {
        let rig = try RigController(radio: .TenTec.jupiter, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("?O\r".utf8), response: Data("O1\r".utf8))
        #expect(await RigctldCommandHandler(rigController: rig).handle(.getSplitVFO).formatDefault() == "1\nVFOA\n")
    }
}
