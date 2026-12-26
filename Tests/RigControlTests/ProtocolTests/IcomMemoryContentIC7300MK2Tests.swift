import Foundation
import Testing
@testable import RigControl

/// IC-7300MK2 `1A 00` memory content, frames built from the CI-V Reference
/// Guide, "Memory channel content" (p. 17): channel (2), split/select (1),
/// receive block (14), transmit block (14), name (16). Blocks: frequency as
/// `03` (p. 16), mode and filter as `04` (p. 16), DATA/tone digit, repeater
/// tone and tone squelch as `1B 00` / `1B 01` (p. 23).
@Suite struct IcomMemoryContentIC7300MK2Tests {

    private static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    private func ic7300MK2() async throws -> (IcomCIVProtocol, MockSerialTransport) {
        let rig = try RigController(radio: .Icom.ic7300MK2(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        #expect(await proto.civAddress == 0xB6)
        return (proto, mock)
    }

    private static let ack: [UInt8] = [0xFE, 0xFE, 0xE0, 0xB6, 0xFB, 0xFD]
    private static let nak: [UInt8] = [0xFE, 0xFE, 0xE0, 0xB6, 0xFA, 0xFD]

    private static func name(_ text: String) -> [UInt8] {
        Array(text.utf8) + [UInt8](repeating: 0x20, count: 16 - text.utf8.count)
    }

    /// 14.074 MHz USB, DATA on, FIL1, tone off, unused tones 88.5 Hz.
    private static let ft8Block: [UInt8] = [
        0x00, 0x40, 0x07, 0x14, 0x00,   // 14.074000 MHz (p. 16)
        0x01, 0x01,                     // USB, FIL1 (p. 16)
        0x10,                           // DATA on, tone off (p. 17, 11)
        0x00, 0x08, 0x85,               // repeater tone 88.5 Hz (p. 23)
        0x00, 0x08, 0x85,               // tone squelch 88.5 Hz
    ]

    /// Read of channel 5: `1A 00 00 05`, answered with split off and the
    /// receive data repeated in the transmit block, as the manual recommends.
    static let channel5Query: [UInt8] = [0xFE, 0xFE, 0xB6, 0xE0, 0x1A, 0x00, 0x00, 0x05, 0xFD]
    static let channel5Reply: [UInt8] =
        [0xFE, 0xFE, 0xE0, 0xB6, 0x1A, 0x00, 0x00, 0x05, 0x00] + ft8Block + ft8Block + name("FT8") + [0xFD]

    @Test func recordLengthIsTheManuals47Bytes() {
        #expect(IcomMemoryContentLayout.ic7300MK2.recordLength == 47)
        #expect(IcomMemoryContentLayout.ic7600.recordLength == 27)
        #expect(IcomMemoryContentLayout.layout(for: .ic7300mk2) == .ic7300MK2)
        #expect(IcomMemoryContentLayout.layout(for: .ic7300) == nil)
        #expect(IcomMemoryContentLayout.layout(for: .ic7100) == nil)
        #expect(IcomMemoryContentLayout.layout(for: .ic9700) == nil)
    }

    @Test func readsAProgrammedChannel() async throws {
        let (proto, mock) = try await ic7300MK2()
        await mock.setResponse(for: Data(Self.channel5Query), response: Data(Self.channel5Reply))

        let channel = try await proto.getMemoryChannel(5)

        #expect(await mock.recordedWrites == [Data(Self.channel5Query)])
        #expect(channel == MemoryChannel(number: 5, frequency: 14_074_000, mode: .dataUSB, name: "FT8",
                                         filterSelection: 1, dataMode: true))
    }

    @Test func readsASplitChannelsTransmitFrequency() async throws {
        let (proto, mock) = try await ic7300MK2()
        var rx = Self.ft8Block
        rx[1] = 0x50; rx[2] = 0x19; rx[7] = 0x00   // 14.195 MHz, DATA off
        var tx = rx
        tx[2] = 0x22   // 14.225 MHz
        let query: [UInt8] = [0xFE, 0xFE, 0xB6, 0xE0, 0x1A, 0x00, 0x00, 0x12, 0xFD]
        let reply = [0xFE, 0xFE, 0xE0, 0xB6, 0x1A, 0x00, 0x00, 0x12, 0x12] + rx + tx + Self.name("DX") + [0xFD]
        await mock.setResponse(for: Data(query), response: Data(reply))

        let channel = try await proto.getMemoryChannel(12)

        // Split on, select memory ★2 (not carried by MemoryChannel).
        #expect(channel == MemoryChannel(number: 12, frequency: 14_195_000, mode: .usb, name: "DX",
                                         splitEnabled: true, txFrequency: 14_225_000, filterSelection: 1))
    }

    /// The manual's clear form, `1A 00 XX XX FF` (p. 17), is what a blank
    /// channel reads back.
    @Test func blankChannelIsCommandFailed() async throws {
        let (proto, mock) = try await ic7300MK2()
        await mock.setResponse(for: Data([0xFE, 0xFE, 0xB6, 0xE0, 0x1A, 0x00, 0x00, 0x07, 0xFD]),
                               response: Data([0xFE, 0xFE, 0xE0, 0xB6, 0x1A, 0x00, 0x00, 0x07, 0xFF, 0xFD]))
        let error = await #expect(throws: RigError.self) { _ = try await proto.getMemoryChannel(7) }
        guard case .commandFailed(let message)? = error else { Issue.record("\(String(describing: error))"); return }
        #expect(message.contains("empty"))
    }

    @Test func shortOrForeignRepliesAreInvalid() async throws {
        let (proto, mock) = try await ic7300MK2()
        // A 27-byte IC-7600 record is not an IC-7300MK2 record.
        let short = Array(Self.channel5Reply.prefix(9 + 14)) + Self.name("FT8").prefix(10) + [0xFD]
        await mock.setResponse(for: Data(Self.channel5Query), response: Data(short))
        await #expect(throws: RigError.invalidResponse) { _ = try await proto.getMemoryChannel(5) }

        var other = Self.channel5Reply
        other[7] = 0x06
        await mock.setResponse(for: Data(Self.channel5Query), response: Data(other))
        await #expect(throws: RigError.invalidResponse) { _ = try await proto.getMemoryChannel(5) }
    }

    @Test func writesARepeaterChannel() async throws {
        let (proto, mock) = try await ic7300MK2()
        let block: [UInt8] = [
            0x00, 0x00, 0x62, 0x29, 0x00,   // 29.620000 MHz
            0x05, 0x01,                     // FM, FIL1
            0x01,                           // DATA off, TONE
            0x00, 0x10, 0x35,               // repeater tone 103.5 Hz
            0x00, 0x08, 0x85,               // tone squelch unset: 88.5 Hz
        ]
        let frame = [0xFE, 0xFE, 0xB6, 0xE0, 0x1A, 0x00, 0x00, 0x20, 0x00] + block + block
            + Self.name("10m RPT") + [0xFD]
        await mock.setResponse(for: Data(frame), response: Data(Self.ack))

        try await proto.setMemoryChannel(MemoryChannel(number: 20, frequency: 29_620_000, mode: .fm,
                                                       name: "10m RPT", toneFrequency: 103.5))
        #expect(await mock.recordedWrites.map { Self.hex([UInt8]($0)) } == [Self.hex(frame)])

        await mock.setResponse(for: Data(frame), response: Data(Self.nak))
        let error = await #expect(throws: RigError.self) {
            try await proto.setMemoryChannel(MemoryChannel(number: 20, frequency: 29_620_000, mode: .fm,
                                                           name: "10m RPT", toneFrequency: 103.5))
        }
        guard case .commandFailed? = error else { Issue.record("\(String(describing: error))"); return }
    }

    @Test func splitWriteCarriesTheTransmitFrequencyAndRoundTrips() async throws {
        let (proto, _) = try await ic7300MK2()
        let channel = MemoryChannel(number: 12, frequency: 14_195_000, mode: .usb, name: "DX",
                                    splitEnabled: true, txFrequency: 14_225_000, filterSelection: 2)
        let record = try await proto.memoryContentRecord(channel, layout: .ic7300MK2)
        #expect(record.count == 47)
        #expect(Self.hex(Array(record[0...2])) == "00 12 10")
        #expect(Self.hex(Array(record[3...16])) == "00 50 19 14 00 01 02 00 00 08 85 00 08 85")
        #expect(Self.hex(Array(record[17...30])) == "00 50 22 14 00 01 02 00 00 08 85 00 08 85")
        #expect(Array(record[31...]) == Self.name("DX"))

        let decoded = try await proto.decodeMemoryContentRecord(record, number: 12, layout: .ic7300MK2)
        #expect(decoded == channel)
    }

    @Test func readThenWriteSendsTheSameRecord() async throws {
        let (proto, mock) = try await ic7300MK2()
        await mock.setResponse(for: Data(Self.channel5Query), response: Data(Self.channel5Reply))
        let channel = try await proto.getMemoryChannel(5)
        let written = try await proto.memoryContentRecord(channel, layout: .ic7300MK2)
        #expect(written == Array(Self.channel5Reply[6..<(6 + 47)]))
    }

    @Test func refusesWhatTheRecordCannotCarryBeforeSending() async throws {
        let (proto, mock) = try await ic7300MK2()
        let dcs = MemoryChannel(number: 5, frequency: 29_620_000, mode: .fm, dcsCode: 23)
        let error = await #expect(throws: RigError.self) { try await proto.setMemoryChannel(dcs) }
        guard case .unsupportedOperation? = error else { Issue.record("\(String(describing: error))"); return }

        let refused: [(MemoryChannel, String)] = [
            (MemoryChannel(number: 0, frequency: 14_074_000, mode: .usb), "IC-7300MK2 memory channels are 1...101"),
            (MemoryChannel(number: 102, frequency: 14_074_000, mode: .usb), "IC-7300MK2 memory channels are 1...101"),
            (MemoryChannel(number: 100, frequency: 14_000_000, mode: .usb, splitEnabled: true,
                           txFrequency: 14_100_000), "IC-7300MK2 scan edges cannot be split"),
            (MemoryChannel(number: 5, frequency: 14_074_000, mode: .usb, txFrequency: 14_100_000),
             "txFrequency needs splitEnabled"),
            (MemoryChannel(number: 5, frequency: 14_074_000, mode: .usb, name: "Seventeen chars!!"),
             "IC-7300MK2 memory names are up to 16 printable ASCII characters"),
        ]
        for (channel, message) in refused {
            await #expect(throws: RigError.invalidParameter(message)) { try await proto.setMemoryChannel(channel) }
        }
        await #expect(throws: RigError.invalidParameter("IC-7300MK2 memory channels are 1...101")) {
            _ = try await proto.getMemoryChannel(0)
        }
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// The block has one tone-type digit. A repeater tone and a tone squelch
    /// with no cross tone used to be written as TSQL only, dropping the
    /// repeater tone; it is refused before I/O, as the banked writer does.
    @Test func refusesTwoToneTypesWithoutCrossToneBeforeSending() async throws {
        let (proto, mock) = try await ic7300MK2()
        let both = MemoryChannel(number: 5, frequency: 29_620_000, mode: .fm,
                                 toneFrequency: 88.5, toneSqelchFrequency: 100.0)
        await #expect(throws: RigError.unsupportedOperation(
            "IC-7300MK2 memory channels cannot store more than one tone type")) {
            try await proto.setMemoryChannel(both)
        }
        // The IC-7600 layout goes through the same record builder.
        await #expect(throws: RigError.unsupportedOperation(
            "IC-7600 memory channels cannot store more than one tone type")) {
            _ = try await proto.memoryContentRecord(both, layout: .ic7600)
        }
        #expect(await mock.recordedWrites.isEmpty)
        // Either tone alone still builds a record.
        for single in [MemoryChannel(number: 5, frequency: 29_620_000, mode: .fm, toneFrequency: 88.5),
                       MemoryChannel(number: 5, frequency: 29_620_000, mode: .fm, toneSqelchFrequency: 100.0)] {
            _ = try await proto.memoryContentRecord(single, layout: .ic7300MK2)
        }
    }
}
