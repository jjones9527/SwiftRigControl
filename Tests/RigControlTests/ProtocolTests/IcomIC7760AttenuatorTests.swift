import Foundation
import Testing
@testable import RigControl

/// The IC-7760 attenuator steps 6 ... 45 dB (Hamlib `ic7760.c:326` at
/// 814b01163), sent and read as the dB in BCD (`icom.c:3878-3883`, `4938`).
/// Raised by upstream 5a33af2cb, which documents 3 ... 45 dB in 3 dB steps.
@Suite struct IcomIC7760AttenuatorTests {

    private func make(_ radio: RadioDefinition) async throws -> (IcomCIVProtocol, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = await rig.rawProtocol as! IcomCIVProtocol
        let mock = await proto.transport as! MockSerialTransport
        await mock.reset()
        return (proto, mock, await proto.civAddress)
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }

    @Test(arguments: [(24, UInt8(0x24)), (36, 0x36), (45, 0x45), (6, 0x06), (30, 0x30)])
    func ic7760SendsAndReadsEveryListedStep(dB: Int, code: UInt8) async throws {
        let (icom, mock, address) = try await make(.Icom.ic7760())
        let set = frame(address, [0x11, code])
        await mock.setResponse(for: set, response: reply(address, [0xFB]))
        try await icom.setAttenuator(dB)
        #expect(await mock.recordedWrites == [set])
        await mock.setResponse(for: frame(address, [0x11]), response: reply(address, [0x11, code]))
        #expect(try await icom.getAttenuator() == dB)
    }

    @Test(arguments: [24, 36])
    func otherRadiosStillRefuseTheIC7760Steps(dB: Int) async throws {
        let (icom, mock, _) = try await make(.Icom.ic7610())
        await #expect(throws: RigError.self) { try await icom.setAttenuator(dB) }
        #expect(await mock.recordedWrites.isEmpty)
    }
}
