import Foundation
import Testing
@testable import RigControl

/// Hamlib sends Icom channel numbers as big-endian BCD (`to_bcd_be`); the
/// content commands used to send them little-endian.
@Suite struct IcomChannelNumberEncodingTests {

    @Test func channelNumbersAreBigEndianBCD() async throws {
        let rig = try RigController(radio: .Icom.ic7600(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        #expect(await proto.encodeChannelNumber(5) == [0x00, 0x05])
        #expect(await proto.encodeChannelNumber(123) == [0x01, 0x23])
        #expect(await proto.encodeChannelNumber(99) == [0x00, 0x99])
        #expect(await proto.encodeChannelNumber(1234) == [0x12, 0x34])
    }

    @Test func readAndClearSendTheNumberBigEndian() async throws {
        let rig = try RigController(radio: .Icom.ic7600(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        let address = await proto.civAddress
        // 100 is the IC-7600's scan edge P1 (`0100`, manual p. 159), its highest
        // channel number above 99.
        _ = try? await proto.getMemoryChannel(100)
        #expect(await mock.recordedWrites.first == Data([0xFE, 0xFE, address, 0xE0, 0x1A, 0x00, 0x01, 0x00, 0xFD]))
        await mock.reset()
        // Clear selects the channel with `08` first (it used to send `0B <channel>`).
        try? await proto.clearMemoryChannel(123)
        #expect(await mock.recordedWrites.first == Data([0xFE, 0xFE, address, 0xE0, 0x08, 0x01, 0x23, 0xFD]))
    }
}
