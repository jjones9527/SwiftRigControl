import Foundation
import Testing
@testable import RigControl

/// `ic746pro_set_channel` (ic746.c:1095) through rigctld's `H`. Mock-tested only.
@Suite("IC-746PRO set_channel")
struct IcomChannelWriteTests {

    private func make(_ radio: RadioDefinition = .Icom.ic746PRO()) async throws -> (RigctldCommandHandler, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = await proto.transport as! MockSerialTransport
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock, await proto.civAddress)
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func ack(_ address: UInt8) -> Data { Data([0xFE, 0xFE, 0xE0, address, 0xFB, 0xFD]) }

    // MEM row caps: FREQ MODE WIDTH TXFREQ TXMODE TXWIDTH SPLIT RPTRSHIFT FUNC? TONE CTCSS DCSCODE FLAG NAME.
    /// The IC-7400 is the same Hamlib model (`ic746pro_caps`, ic746.c:418).
    @Test(arguments: [RadioDefinition.Icom.ic746PRO(), .Icom.ic7400()])
    func writesTheRecordAtHamlibsOffsets(radio: RadioDefinition) async throws {
        let (handler, mock, address) = try await make(radio)
        // 7.074 MHz LSB 2.4 kHz (medium), TX 7.2 MHz USB 1.8 kHz (narrow), split, shift +, tone 88.5 Hz, skip+data flags, name.
        let body = ["7074000", "LSB", "2400", "7200000", "USB", "1800", "1", "+", "885", "0", "0", "3", "TESTNAME"]
        let rx: [UInt8] = [0x00, 0x40, 0x07, 0x07, 0x00, 0x00, 0x02, 0x01, 0x02, 0x00, 0x08, 0x85, 0x00, 0x08, 0x85, 0x00, 0x23]
        let tx: [UInt8] = [0x00, 0x00, 0x20, 0x07, 0x00, 0x01, 0x03, 0x01, 0x02, 0x00, 0x08, 0x85, 0x00, 0x08, 0x85, 0x00, 0x23]
        var record: [UInt8] = [0x10]
        record += rx
        record += tx
        record += Array("TESTNAME".utf8)
        record.append(0x00)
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

    // MARK: IC-R75 (icr75_get_channel / icr75_set_channel)

    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }

    @Test func r75WritesTheRecordWithAnUnsetFilterByte() async throws {
        let (handler, mock, address) = try await make(.Icom.icR75())
        // ANT FREQ MODE WIDTH FLAG NAME
        let body = ["1", "10000000", "AM", "0", "0", "R75TEST!X"]
        let data: [UInt8] = [0x1A, 0x00, 0x00, 0x05, 0x01, 0x00, 0x00, 0x00, 0x10, 0x00, 0x02, 0xFF, 0x00, 0x00, 0x01] + Array("R75TEST!".utf8)
        let command = frame(address, data)
        await mock.setResponse(for: command, response: ack(address))
        #expect(await handler.handle(.setChannel(target: "5", body: body)).returnCode == .ok)
        #expect(await mock.recordedWrites == [command])
    }

    @Test func r75ReadsARecordAndABlankChannel() async throws {
        let (handler, mock, address) = try await make(.Icom.icR75())
        let record: [UInt8] = [0x1A, 0x00, 0x00, 0x05, 0x00, 0x00, 0x40, 0x07, 0x07, 0x00, 0x00, 0x01, 0x01, 0x00, 0x02] + Array("ABCDEFGH".utf8)
        await mock.setResponse(for: frame(address, [0x1A, 0x00, 0x00, 0x05]), response: reply(address, record))
        let response = await handler.handle(.getChannel(target: "5", readOnly: 1))
        #expect(response.returnCode == .ok)
        #expect(response.data[0] == "Channel: 5, Name: 'ABCDEFGH'")
        #expect(response.data[1].hasPrefix("VFO: MEM, Antenna: 2"))
        #expect(response.data[2] == "Freq:   7.0740000 MHz\tMode:   LSB\tWidth:   6.0000 kHz")
        #expect(response.data.last?.contains("ATT: 20") == true)

        await mock.setResponse(for: frame(address, [0x1A, 0x00, 0x00, 0x09]), response: reply(address, [0x1A, 0x00, 0x00, 0x09, 0xFF]))
        let blank = await handler.handle(.getChannel(target: "9", readOnly: 1))
        #expect(blank.data[0] == "Channel: 9, Name: '        '")
        await mock.reset()
        #expect(await handler.handle(.getChannel(target: "9", readOnly: 0)).returnCode == .notImplemented)
    }
}
