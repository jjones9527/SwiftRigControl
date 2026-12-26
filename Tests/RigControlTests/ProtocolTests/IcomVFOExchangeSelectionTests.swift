import Foundation
import Testing
@testable import RigControl

/// XCHG (`07 B0`) swaps VFO contents and leaves the selection, so the
/// current VFO is not flipped. Hamlib: `rig_vfo_op` only expires its cached
/// VFO readback after XCHG / TOGGLE (`rig.c:7826-7837`), `icom_vfo_op` only
/// resets the frequency/mode cache (`icom.c:9033`), and neither changes
/// `current_vfo` (Hamlib `ba5c3640c`). TOGGLE has no Icom case.
@Suite struct IcomVFOExchangeSelectionTests {

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }

    /// 144.174 MHz in CI-V BCD.
    private let hz: [UInt8] = [0x00, 0x40, 0x17, 0x44, 0x01]

    private func make(_ radio: RadioDefinition) async throws -> (RigController, IcomCIVProtocol, MockTransport, UInt8) {
        let mock = MockTransport()
        let rig = try RigController(radio: radio, transport: mock)
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        return (rig, proto, mock, await proto.civAddress)
    }

    /// IC-9700 with VFO B selected: after XCHG, `.a` is still the unselected
    /// VFO (`25 01`) and `.b` the selected one (`25 00`), as Hamlib's
    /// `icom_get_vfo_number_x25x26` answers with `current_vfo` still B.
    @Test func ic9700ExchangeKeepsTheSelectedVFOByte() async throws {
        let (rig, proto, mock, address) = try await make(.Icom.ic9700())
        try await rig.connect()
        await mock.reset()  // the satellite-mode read at connect (`16 5A`)
        await mock.setResponse(for: frame(address, [0x25, 0x01]), response: reply(address, [0x25, 0x01] + hz))
        await mock.setResponse(for: frame(address, [0x25, 0x00]), response: reply(address, [0x25, 0x00] + hz))

        try await rig.selectVFO(.b)
        try await rig.performVFOOperation(.exchange)
        #expect(await proto.currentVFO == .b)
        _ = try await rig.frequency(vfo: .a, cached: false)
        _ = try await rig.frequency(vfo: .b, cached: false)
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0x01]), frame(address, [0x07, 0xB0]),
            frame(address, [0x25, 0x01]), frame(address, [0x25, 0x00]),
        ])
    }

    /// IC-7600: the selection after XCHG comes from the radio, not a cache.
    @Test func ic7600SelectionIsReadAgainAfterExchange() async throws {
        let (rig, proto, mock, address) = try await make(.Icom.ic7600())
        await mock.setResponse(for: frame(address, [0x07, 0xD2]), response: reply(address, [0x07, 0xD2, 0x01]))
        try await rig.connect()
        #expect(await proto.currentVFO == .sub)

        try await rig.performVFOOperation(.exchange)
        #expect(await proto.currentVFO == .sub)
        await mock.setResponse(for: frame(address, [0x07, 0xD2]), response: reply(address, [0x07, 0xD2, 0x00]))
        #expect(try await rig.currentVFO() == .main)
        #expect(await proto.currentVFO == .main)
        #expect(Array(await mock.recordedWrites.suffix(2)) == [
            frame(address, [0x07, 0xB0]), frame(address, [0x07, 0xD2]),
        ])
    }

    @Test func toggleIsNotOfferedOnIcom() async throws {
        let (rig, _, mock, _) = try await make(.Icom.ic7100())
        try await rig.connect()
        await #expect(throws: RigError.self) { try await rig.performVFOOperation(.toggle) }
        #expect(await mock.recordedWrites.isEmpty)
    }
}
