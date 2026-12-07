import Foundation
import Testing
@testable import RigControl

/// `ic746pro_set_channel` (ic746.c:1095) through rigctld's `H`. Mock-tested only.
@Suite("IC-746PRO set_channel")
struct IcomChannelWriteTests {

    private func make() async throws -> (RigctldCommandHandler, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: .Icom.ic746PRO(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = await proto.transport as! MockSerialTransport
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock, await proto.civAddress)
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func ack(_ address: UInt8) -> Data { Data([0xFE, 0xFE, 0xE0, address, 0xFB, 0xFD]) }

    // MEM row caps: FREQ MODE WIDTH TXFREQ TXMODE TXWIDTH SPLIT RPTRSHIFT FUNC? TONE CTCSS DCSCODE FLAG NAME.
    @Test func writesTheRecordAtHamlibsOffsets() async throws {
        let (handler, mock, address) = try await make()
        // 7.074 MHz LSB 2.4 kHz (medium), TX 7.2 MHz USB 1.8 kHz (narrow), split, shift +, tone 88.5 Hz, skip+data flags, name.
        let body = ["7074000", "LSB", "2400", "7200000", "USB", "1800", "1", "+", "885", "0", "0", "3", "TESTNAME"]
        let rx: [UInt8] = [0x00, 0x40, 0x07, 0x07, 0x00, 0x00, 0x02, 0x01, 0x02, 0x00, 0x08, 0x85, 0x00, 0x08, 0x85, 0x00, 0x23]
        let tx: [UInt8] = [0x00, 0x00, 0x20, 0x07, 0x00, 0x01, 0x03, 0x01, 0x02, 0x00, 0x08, 0x85, 0x00, 0x08, 0x85, 0x00, 0x23]
        let record = [0x10] + rx + tx + Array("TESTNAME".utf8) + [0x00]
        let command = frame(address, [0x1A, 0x00, 0x00, 0x05] + record)
        await mock.setResponse(for: command, response: ack(address))
        let response = await handler.handle(.setChannel(target: "5", body: body))
        #expect(response.returnCode == .ok)
        #expect(await mock.recordedWrites == [command])
    }

    @Test func aTransmitModeOfNoneIsRefusedAndAnEmptyWriteErases() async throws {
        let (handler, mock, address) = try await make()
        let noTx = ["7074000", "LSB", "0", "0", "None", "0", "0", "None", "0", "0", "0", "0", ""]
        #expect(await handler.handle(.setChannel(target: "5", body: noTx)).returnCode == .invalidParam)
        #expect(await mock.recordedWrites.isEmpty)

        let select = frame(address, [0x08, 0x00, 0x05])
        let clear = frame(address, [0x0B])
        await mock.setResponse(for: select, response: ack(address))
        await mock.setResponse(for: clear, response: ack(address))
        let empty = ["0", "", "0", "0", "", "0", "0", "None", "0", "0", "0", "0", ""]
        #expect(await handler.handle(.setChannel(target: "5", body: empty)).returnCode == .ok)
        #expect(await mock.recordedWrites == [select, clear])
    }
}
