import Foundation
import Testing
@testable import RigControl

/// DCD (`15 01`) on the current VFO B, on Icom-family radios that have no
/// select-and-restore routing (`requiresVFOSelection` false).
///
/// Hamlib `ba5c3640c` `rig_get_dcd` calls the backend with no `set_vfo` for
/// `RIG_VFO_CURR` or the current VFO (`rig.c:5034-5038`), and
/// `icom_get_dcd` (`icom.c:5660`) sends one bare `15 01`. The reachability
/// check used to refuse receiver B before any I/O even after `V VFOB`; the
/// same rule was fixed for receiver settings in
/// `RigctldReceiverSettingOnVFOBTests`.
@Suite struct IcomDCDOnVFOBTests {

    private let parser = RigctldCommandParser()

    private static let radios: [(String, RadioDefinition)] = [
        ("IC-7000", .Icom.ic7000()), ("IC-703", .Icom.ic703()), ("IC-718", .Icom.ic718()),
        ("IC-7200", .Icom.ic7200()), ("IC-7410", .Icom.ic7410()), ("IC-R7100", .Icom.icR7100()),
        ("IC-R75", .Icom.icR75()), ("ID-51", .Icom.id51()), ("ID-52", .Icom.id52()),
        ("ID-52 PLUS", .Icom.id52Plus()), ("G90", .Xiegu.g90), ("X6100", .Xiegu.x6100),
        ("X6200", .Xiegu.x6200),
    ]
    static let names = radios.map(\.0)

    private func makeIcom(_ name: String) async throws
        -> (RigController, RigctldCommandHandler, MockSerialTransport, UInt8) {
        let radio = try #require(Self.radios.first { $0.0 == name }?.1)
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        let address = await proto.civAddress
        await mock.setResponse(
            for: frame(address, [0x15, 0x01]),
            response: Data([0xFE, 0xFE, 0xE0, address, 0x15, 0x01, 0x01, 0xFD]))
        return (rig, RigctldCommandHandler(rigController: rig), mock, address)
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD])
    }

    @Test("rigctld \\get_dcd after V VFOB: one bare 15 01", arguments: names)
    func bridgeReadsTheSelectedVFOB(name: String) async throws {
        let (_, handler, mock, address) = try await makeIcom(name)
        #expect(await handler.handle(try parser.parse("V VFOB")).returnCode == .ok)
        await mock.reset()
        await mock.setResponse(
            for: frame(address, [0x15, 0x01]),
            response: Data([0xFE, 0xFE, 0xE0, address, 0x15, 0x01, 0x01, 0xFD]))

        let response = await handler.handle(try parser.parse("\\get_dcd"))
        #expect(response.returnCode == .ok)
        #expect(await mock.recordedWrites == [frame(address, [0x15, 0x01])])
    }

    @Test func libraryCallOnSelectedVFOBReadsOneFrame() async throws {
        let (rig, _, mock, address) = try await makeIcom("ID-51")
        try await rig.selectVFO(.b)
        await mock.reset()
        await mock.setResponse(
            for: frame(address, [0x15, 0x01]),
            response: Data([0xFE, 0xFE, 0xE0, address, 0x15, 0x01, 0x01, 0xFD]))

        #expect(try await rig.dcd(vfo: .b))
        #expect(await mock.recordedWrites == [frame(address, [0x15, 0x01])])
    }

    /// Receiver B while A is selected is selected, read and A selected
    /// again (decided 2026-12-28, #16; Hamlib `rig_get_dcd`,
    /// `rig.c:5043-5055`). Was refused before any I/O through wave 8.
    @Test func explicitVFOBWhileOnVFOASelectsBAndRestoresA() async throws {
        let (rig, _, mock, address) = try await makeIcom("IC-7000")
        #expect(try await rig.dcd(vfo: .b))
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0x01]), frame(address, [0x15, 0x01]), frame(address, [0x07, 0x00]),
        ])
    }
}
