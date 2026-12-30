import Foundation
import Testing
@testable import RigControl

/// IC-7100 / IC-9700 `1A 00` records addressed by bank / band
/// (IcomCIVProtocol+BankedMemoryContent). Layouts from the IC-7100 CI-V
/// manual p. 20-16 and the IC-9700 CI-V manual p. 14; mock-tested only.
@Suite struct IcomBankedMemoryContentTests {

    private func make(_ radio: RadioDefinition) async throws -> (IcomCIVProtocol, MockTransport, UInt8) {
        let mock = MockTransport()
        let proto = try #require(radio.createProtocol(transport: mock) as? IcomCIVProtocol)
        try await proto.connect()
        await mock.reset()
        return (proto, mock, await proto.civAddress)
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }
    private func ack(_ address: UInt8) -> Data { Data([0xFE, 0xFE, 0xE0, address, 0xFB, 0xFD]) }

    /// 145.430 MHz FM FIL1, duplex -, TONE 103.5 Hz, offset 600 kHz.
    private func block(frequency: [UInt8]) -> [UInt8] {
        var bytes = frequency
        bytes += [0x05, 0x01, 0x00, 0x11, 0x00]          // FM, FIL1, DATA off, duplex- | TONE, DSQL off
        bytes += [0x00, 0x10, 0x35, 0x00, 0x08, 0x85]    // tone 103.5, tone squelch 88.5
        bytes += [0x00, 0x00, 0x23, 0x00]                // DTCS normal 023, CSQL code 00
        bytes += [0x00, 0x60, 0x00]                      // offset 600 kHz
        bytes += [UInt8](repeating: 0x20, count: 24)     // UR, R1, R2
        return bytes
    }

    private let rxFrequency: [UInt8] = [0x00, 0x00, 0x43, 0x45, 0x01]   // 145.430 MHz
    private let repeater = MemoryChannel(number: 12, frequency: 145_430_000, mode: .fm, name: "VE3RPT",
                                         toneFrequency: 103.5, duplexOffset: -600_000, filterSelection: 1)

    private func record(group: UInt8, flags: UInt8 = 0x00, tx: [UInt8]? = nil) -> [UInt8] {
        [group, 0x00, 0x12, flags] + block(frequency: rxFrequency) + block(frequency: tx ?? rxFrequency)
            + Array("VE3RPT".utf8) + [UInt8](repeating: 0x20, count: 10)
    }

    /// The IC-9700 record has one block (bench, 2026-12-25).
    private func ic9700Record(group: UInt8) -> [UInt8] {
        [group, 0x00, 0x12, 0x00] + block(frequency: rxFrequency)
            + Array("VE3RPT".utf8) + [UInt8](repeating: 0x20, count: 10)
    }

    /// The reply the bench IC-9700 gave for `1A 00 01 00 01` on 2026-12-25:
    /// 146.745 MHz FM FIL1, duplex -, tone type 7, tone 110.9 / 110.9 Hz,
    /// DTCS 023, offset 600 kHz, 67 bytes.
    private func benchRecord(duplexTone: UInt8 = 0x17) -> [UInt8] {
        [
            0x01, 0x00, 0x01, 0x00, 0x00, 0x50, 0x74, 0x46, 0x01, 0x05, 0x01, 0x00, duplexTone, 0x00,
            0x00, 0x11, 0x09, 0x00, 0x11, 0x09, 0x00, 0x00, 0x23, 0x00, 0x00, 0x60, 0x00,
            0x43, 0x51, 0x43, 0x51, 0x43, 0x51, 0x20, 0x20,
        ] + [UInt8](repeating: 0x20, count: 16) + Array("VE2RAO Aylmer   ".utf8)
    }

    /// Tone type 7 is TONE(T)/DTCS(R) by the IC-9700's `16 5D` table (CI-V
    /// manual p. 5; the `1A 00` table on p. 14 lists only 0-3): it reads as a
    /// cross tone. The radio rejects that type in a write, so it is refused.
    @Test func ic9700BenchRecordsSplitToneTypeRoundTrips() async throws {
        let (proto, mock, address) = try await make(.Icom.ic9700())
        let bench = benchRecord()
        #expect(bench.count == 67)
        await mock.setResponse(for: frame(address, [0x1A, 0x00, 0x01, 0x00, 0x01]),
                               response: reply(address, [0x1A, 0x00] + bench))
        let channel = try await proto.getMemoryChannel(1, band: .vhf144)
        #expect(channel == MemoryChannel(
            number: 1, frequency: 146_745_000, mode: .fm, name: "VE2RAO Aylmer",
            toneFrequency: 110.9, dcsCode: 23, crossToneMode: .toneToDCS,
            duplexOffset: -600_000, filterSelection: 1))

        // Bench 2026-12-30: the radio answers `FA` to a write with tone types
        // 4-9 (even a copy of this record), so the cross tone is refused unsent.
        await mock.reset()
        await #expect(throws: RigError.unsupportedOperation(
            "The IC-9700 rejects a memory write with a cross tone type; set it on the radio")) {
            try await proto.setMemoryChannel(channel, band: .vhf144)
        }
        #expect(await mock.recordedWrites.isEmpty)

        // The same channel with a plain tone writes the radio's bytes except
        // the tone type, the unused tone squelch (88.5 Hz; the radio held
        // 110.9) and the UR call sign (spaces; the radio held CQCQCQ).
        let plain = MemoryChannel(
            number: 1, frequency: 146_745_000, mode: .fm, name: "VE2RAO Aylmer",
            toneFrequency: 110.9, duplexOffset: -600_000, filterSelection: 1)
        var written = try await proto.bankedRecord(plain, group: 0x01, hasSplit: false)
        #expect(written[12] == 0x11)
        #expect(Array(written[17...19]) == [0x00, 0x08, 0x85])
        #expect(written[27...34].allSatisfy { $0 == 0x20 })
        written[12] = bench[12]
        written.replaceSubrange(17...19, with: bench[17...19])
        written.replaceSubrange(27...34, with: bench[27...34])
        #expect(written == bench)

        let sent = frame(address, [0x1A, 0x00] + (try await proto.bankedRecord(plain, group: 0x01, hasSplit: false)))
        await mock.setResponse(for: sent, response: ack(address))
        try await proto.setMemoryChannel(plain, band: .vhf144)
        #expect(await mock.recordedWrites == [sent])
    }

    /// A tone-type nibble that is no tone type is garbage.
    @Test func ic9700ToneTypesOutsideTheTableAreInvalid() async throws {
        let (proto, _, _) = try await make(.Icom.ic9700())
        for garbage: UInt8 in [0x04, 0x05, 0x0A, 0x0F] {
            await #expect(throws: RigError.invalidResponse) {
                _ = try await proto.decodeBankedRecord(benchRecord(duplexTone: 0x10 | garbage), number: 1)
            }
        }
    }

    /// Each IC-9700 split type reads as its cross mode with exactly the values
    /// that type uses (repeater tone 10-12, tone squelch 13-15, DTCS 16-18 of
    /// the block), and is refused on a write.
    @Test(arguments: [(UInt8(6), CrossToneMode.dcsTransmitOnly), (7, .toneToDCS), (8, .dcsToTone), (9, .toneToTone)])
    func ic9700SplitToneTypesReadButDoNotWrite(_ nibble: UInt8, _ cross: CrossToneMode) async throws {
        let (proto, _, _) = try await make(.Icom.ic9700())
        var record = benchRecord(duplexTone: 0x10 | nibble)
        record.replaceSubrange(17...19, with: [0x00, 0x12, 0x30])   // tone squelch 123.0 Hz
        record.replaceSubrange(20...22, with: [0x00, 0x07, 0x54])   // DTCS 754
        let channel = try await proto.decodeBankedRecord(record, number: 1)
        #expect(channel.crossToneMode == cross)
        #expect(channel.toneFrequency == (nibble == 7 || nibble == 9 ? 110.9 : nil))
        #expect(channel.toneSqelchFrequency == (nibble == 8 || nibble == 9 ? 123.0 : nil))
        #expect(channel.dcsCode == (nibble == 9 ? nil : 754))

        // Read only: the radio rejects these types in a write (bench 2026-12-30).
        await #expect(throws: RigError.unsupportedOperation(
            "The IC-9700 rejects a memory write with a cross tone type; set it on the radio")) {
            _ = try await proto.bankedRecord(channel, group: 0x01, hasSplit: false)
        }
    }

    /// The IC-7100 manual lists tone types 0-3 only: a record holding 6-9 is
    /// refused, and so is writing a cross tone, before any I/O.
    @Test func ic7100RefusesCrossTones() async throws {
        let (proto, mock, _) = try await make(.Icom.ic7100())
        for nibble: UInt8 in 6...9 {
            var bytes = record(group: 0x01)
            bytes[12] = 0x10 | nibble
            await #expect(throws: RigError.unsupportedOperation(
                "IC-7100 memory channel 12 holds tone type \(nibble), which its CI-V manual does not list")) {
                _ = try await proto.decodeBankedRecord(bytes, number: 12)
            }
        }
        let cross = MemoryChannel(number: 1, frequency: 146_745_000, mode: .fm, toneFrequency: 110.9,
                                  dcsCode: 23, crossToneMode: .toneToDCS)
        await #expect(throws: RigError.unsupportedOperation("IC-7100 memory channels cannot store cross tone")) {
            try await proto.setMemoryChannel(cross, bank: .a)
        }
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// A cross mode without exactly its values is an invalid parameter, before any I/O.
    @Test func ic9700RefusesAnIncompleteCrossTone() async throws {
        let (proto, mock, _) = try await make(.Icom.ic9700())
        let missing = MemoryChannel(number: 1, frequency: 146_745_000, mode: .fm, toneFrequency: 110.9,
                                    crossToneMode: .toneToDCS)
        let extra = MemoryChannel(number: 1, frequency: 146_745_000, mode: .fm, toneFrequency: 110.9,
                                  toneSqelchFrequency: 100.0, dcsCode: 23, crossToneMode: .dcsToTone)
        for channel in [missing, extra] {
            await #expect(throws: RigError.self) { try await proto.setMemoryChannel(channel, band: .vhf144) }
        }
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// The same record with a plain TONE (0x11) reads fully, and writing it
    /// back gives the bytes the radio sent for every field MemoryChannel holds.
    @Test func ic9700BenchRecordWithPlainToneRoundTrips() async throws {
        let (proto, mock, address) = try await make(.Icom.ic9700())
        let record = benchRecord(duplexTone: 0x11)
        await mock.setResponse(for: frame(address, [0x1A, 0x00, 0x01, 0x00, 0x01]),
                               response: reply(address, [0x1A, 0x00] + record))
        let channel = try await proto.getMemoryChannel(1, band: .vhf144)
        #expect(channel.frequency == 146_745_000)
        #expect(channel.mode == .fm)
        #expect(channel.name == "VE2RAO Aylmer")
        #expect(channel.duplexOffset == -600_000)
        #expect(channel.toneFrequency == 110.9)
        #expect(channel.toneSqelchFrequency == nil && channel.dcsCode == nil)

        let written = try await proto.bankedRecord(channel, group: 0x01, hasSplit: false)
        // Frequency, mode, filter, DATA, duplex | tone type, repeater tone.
        #expect(Array(written[0...15]) == Array(record[0...15]))
        // Offset and name; the unused tone squelch is written as 88.5 Hz and
        // the D-STAR call signs as spaces (not carried; see the file header).
        #expect(Array(written[24...26]) == Array(record[24...26]))
        #expect(Array(written[51...]) == Array(record[51...]))
    }

    @Test func ic7100WritesTheRecordWithItsBank() async throws {
        let (proto, mock, address) = try await make(.Icom.ic7100())
        let expected = frame(address, [0x1A, 0x00] + record(group: 0x02))
        await mock.setResponse(for: expected, response: ack(address))
        try await proto.setMemoryChannel(repeater, bank: .b)
        #expect(await mock.recordedWrites == [expected])
        #expect(record(group: 0x02).count == 114)
    }

    @Test func ic7100ReadsTheRecordOfItsBank() async throws {
        let (proto, mock, address) = try await make(.Icom.ic7100())
        let request = frame(address, [0x1A, 0x00, 0x05, 0x00, 0x12])
        await mock.setResponse(for: request, response: reply(address, [0x1A, 0x00] + record(group: 0x05)))
        let channel = try await proto.getMemoryChannel(12, bank: .e)
        #expect(await mock.recordedWrites == [request])
        #expect(channel == repeater)
    }

    @Test func ic7100ReadsSplit() async throws {
        let (proto, mock, address) = try await make(.Icom.ic7100())
        let tx: [UInt8] = [0x00, 0x00, 0x03, 0x45, 0x01]  // 145.030 MHz
        await mock.setResponse(for: frame(address, [0x1A, 0x00, 0x01, 0x00, 0x12]),
                               response: reply(address, [0x1A, 0x00] + record(group: 0x01, flags: 0x10, tx: tx)))
        let channel = try await proto.getMemoryChannel(12, bank: .a)
        #expect(channel.splitEnabled == true)
        #expect(channel.txFrequency == 145_030_000)
    }

    @Test func ic9700UsesItsBandAndRefusesSplit() async throws {
        let (proto, mock, address) = try await make(.Icom.ic9700())
        let expected = frame(address, [0x1A, 0x00] + ic9700Record(group: 0x02))
        #expect(ic9700Record(group: 0x02).count == 67)
        await mock.setResponse(for: expected, response: ack(address))
        try await proto.setMemoryChannel(repeater, band: .uhf430)
        #expect(await mock.recordedWrites == [expected])

        let split = MemoryChannel(number: 12, frequency: 145_430_000, mode: .fm,
                                  splitEnabled: true, txFrequency: 145_030_000)
        await mock.reset()
        await #expect(throws: RigError.self) { try await proto.setMemoryChannel(split, band: .vhf144) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func ic9700ReadsABlankChannelAsEmpty() async throws {
        let (proto, mock, address) = try await make(.Icom.ic9700())
        await mock.setResponse(for: frame(address, [0x1A, 0x00, 0x03, 0x00, 0x07]),
                               response: reply(address, [0x1A, 0x00, 0x03, 0x00, 0x07, 0xFF]))
        await #expect(throws: RigError.self) { _ = try await proto.getMemoryChannel(7, band: .shf1200) }
    }

    /// A reply for another bank is not the record asked for.
    @Test func aReplyForAnotherBankIsInvalid() async throws {
        let (proto, mock, address) = try await make(.Icom.ic7100())
        await mock.setResponse(for: frame(address, [0x1A, 0x00, 0x01, 0x00, 0x12]),
                               response: reply(address, [0x1A, 0x00] + record(group: 0x02)))
        await #expect(throws: RigError.invalidResponse) { _ = try await proto.getMemoryChannel(12, bank: .a) }
    }

    /// The wrong radio, a channel out of range and fields the record cannot
    /// carry are refused before any I/O.
    @Test func refusalsDoNoIO() async throws {
        let (ic9700, mock9700, _) = try await make(.Icom.ic9700())
        await #expect(throws: RigError.self) { _ = try await ic9700.getMemoryChannel(1, bank: .a) }
        await #expect(throws: RigError.self) { _ = try await ic9700.getMemoryChannel(108, band: .vhf144) }
        #expect(await mock9700.recordedWrites.isEmpty)

        let (ic7100, mock7100, _) = try await make(.Icom.ic7100())
        await #expect(throws: RigError.self) { _ = try await ic7100.getMemoryChannel(1, band: .vhf144) }
        await #expect(throws: RigError.self) { _ = try await ic7100.getMemoryChannel(0, bank: .a) }
        let twoTones = MemoryChannel(number: 1, frequency: 145_000_000, mode: .fm, toneFrequency: 88.5, dcsCode: 23)
        await #expect(throws: RigError.self) { try await ic7100.setMemoryChannel(twoTones, bank: .a) }
        let badOctal = MemoryChannel(number: 1, frequency: 145_000_000, mode: .fm, dcsCode: 28)
        await #expect(throws: RigError.self) { try await ic7100.setMemoryChannel(badOctal, bank: .a) }
        let splitEdge = MemoryChannel(number: 100, frequency: 145_000_000, mode: .fm,
                                      splitEnabled: true, txFrequency: 145_600_000)
        await #expect(throws: RigError.self) { try await ic7100.setMemoryChannel(splitEdge, bank: .a) }
        #expect(await mock7100.recordedWrites.isEmpty)
    }

    /// DCS and DATA round-trip through the record.
    @Test func dcsAndDataRoundTrip() async throws {
        let (proto, _, _) = try await make(.Icom.ic7100())
        let channel = MemoryChannel(number: 3, frequency: 50_100_000, mode: .usb, dcsCode: 754,
                                    duplexOffset: 1_000_000, filterSelection: 2, dataMode: true)
        let record = try await proto.bankedRecord(channel, group: 0x01, hasSplit: true)
        #expect(Array(record[4 + 5...4 + 8]) == [0x01, 0x02, 0x01, 0x23])
        #expect(Array(record[4 + 16...4 + 22]) == [0x00, 0x07, 0x54, 0x00, 0x00, 0x00, 0x01])
        // Read back, the DATA flag is folded into the mode.
        let readBack = MemoryChannel(number: 3, frequency: 50_100_000, mode: .dataUSB, dcsCode: 754,
                                     duplexOffset: 1_000_000, filterSelection: 2, dataMode: true)
        #expect(try await proto.decodeBankedRecord(record, number: 3) == readBack)
    }
}
