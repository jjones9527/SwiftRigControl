import Foundation
import Testing
@testable import RigControl

/// `getMemoryChannel` / `setMemoryChannel` / `clearMemoryChannel` and memory-set
/// export and import on the Kenwood handhelds, through the ports of Hamlib's
/// `thd72_get_channel`, `thd74_*`, `th_*` and `tmd710_*` channel routines
/// (ba5c3640c). Mock-tested only.
@Suite struct HandheldMemoryContentTests {

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }

    private func make(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (rig, mock)
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: - TH-D72 / TH-D72A (thd72_get_channel, thd72.c:1390)

    /// The text after `ME nnn,` at thd72_parse_channel's offsets (thd72.c:1276): frequency
    /// at 0, step 11, shift 13 (`1` = +), tone status 17, tone number 25 (08 indexes
    /// 88.5 Hz in kenwood42_ctcss_list), offset 37, mode 46 (`0` = FM).
    private static let thd72Record =
        "0145500000,0,1,0,1,0,0,0,08,00,000,0,00600000,0,0000000000,0"

    private static let thd72Channel = MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm, name: "RPTR",
                                                    toneFrequency: 88.5, duplexOffset: 600_000)

    @Test(arguments: [RadioDefinition.Kenwood.thd72A, .Kenwood.thd72])
    func thd72ReadsTheRecordAndTheName(radio: RadioDefinition) async throws {
        let (rig, mock) = try await make(radio)
        await mock.setResponse(for: Self.cr("ME 005"), response: Self.cr("ME 005," + Self.thd72Record))
        await mock.setResponse(for: Self.cr("MN 005"), response: Self.cr("MN 005,RPTR"))
        #expect(try await rig.getMemoryChannel(5) == Self.thd72Channel)
        #expect(await writes(mock) == ["ME 005\r", "MN 005\r"])
        #expect(try await rig.memoryChannelCount() == 1000)
    }

    /// A blank channel is the radio's `N`: the export lists it in `skipped` and goes on.
    @Test func thd72AExportSkipsABlankChannel() async throws {
        let (rig, mock) = try await make(.Kenwood.thd72A)
        await mock.setResponse(for: Self.cr("ME 005"), response: Self.cr("ME 005," + Self.thd72Record))
        await mock.setResponse(for: Self.cr("MN 005"), response: Self.cr("MN 005,RPTR"))
        await mock.setResponse(for: Self.cr("ME 006"), response: Self.cr("N"))
        let export = try await rig.exportMemoryChannels(5...6)
        #expect(export.channelSet.channels == [Self.thd72Channel])
        #expect(export.skipped.map(\.number) == [6])
        #expect(export.notVisited.isEmpty)
        #expect(await writes(mock) == ["ME 005\r", "MN 005\r", "ME 006\r"])
    }

    /// thd72_set_channel is a stub (thd72.c:1269): nothing is written, imports and
    /// clears are refused before any I/O.
    @Test func thd72AWritesAndClearsNothing() async throws {
        let (rig, mock) = try await make(.Kenwood.thd72A)
        await #expect(throws: RigError.self) { try await rig.setMemoryChannel(Self.thd72Channel) }
        await #expect(throws: RigError.self) { try await rig.clearMemoryChannel(5) }
        do {
            _ = try await rig.importMemoryChannels(MemoryChannelSet([Self.thd72Channel]))
            Issue.record("import should have thrown")
        } catch RigError.unsupportedOperation {
        }
        await #expect(throws: RigError.self) {
            _ = try await rig.importMemoryChannels(MemoryChannelSet(), options: MemoryImportOptions(clearingUnlistedChannels: 1...2))
        }
        #expect(await writes(mock).isEmpty)
    }

    /// Bench 2026-12-25 (TH-D72A, channels 1-8): the tone number is a 0-based
    /// index into the 42-tone table, shift 1 is + and 2 is -, mode digit 0 is FM.
    /// Hamlib reads the same (thd72.c:1276-1388 at ba5c3640c).
    @Test(arguments: [(12, 1000), (15, 1109), (16, 1148), (18, 1230), (21, 1365)])
    func thd72ToneNumberIsAZeroBasedIndex(number: Int, tenths: Int) throws {
        for (digit, shift) in [("1", "+"), ("2", "-")] {
            var record = Array(Self.thd72Record)
            record[13] = Character(digit)
            record.replaceSubrange(25...26, with: Array(String(format: "%02d", number)))
            let channel = try THD72Protocol.parseTHD72Channel(record, number: 5)
            #expect(channel.ctcssTone == tenths)
            #expect(channel.shift == shift)
            #expect(channel.mode == "FM")
        }
    }

    @Test func thd72ARefusesANumberOutsideItsMemoriesBeforeIO() async throws {
        let (rig, mock) = try await make(.Kenwood.thd72A)
        await #expect(throws: RigError.self) { _ = try await rig.getMemoryChannel(1000) }
        #expect(await writes(mock).isEmpty)
    }

    // MARK: - TH-D75 (thd74_set_channel erase)

    @Test func thd75ClearsWithAnEmptyMERecordButDoesNotImport() async throws {
        let (rig, mock) = try await make(.Kenwood.thd75)
        await mock.setResponse(for: Self.cr("ME 005,"), response: Self.cr("ME 005"))
        await mock.setResponse(for: Self.cr("ME 005"), response: Self.cr("N"))
        try await rig.clearMemoryChannel(5)
        #expect(await writes(mock) == ["ME 005,\r", "ME 005\r"])

        await mock.reset()
        await #expect(throws: RigError.self) {
            _ = try await rig.importMemoryChannels(MemoryChannelSet([Self.thd72Channel]))
        }
        #expect(await writes(mock).isEmpty)
    }

    // MARK: - TH-F6A / TH-F7E (th_get_channel / th_set_channel)

    @Test(arguments: [RadioDefinition.Kenwood.thF6A, .Kenwood.thF7E])
    func thFamilyReadsTheMemoryWithItsNameAndSkipFlag(radio: RadioDefinition) async throws {
        let (rig, mock) = try await make(radio)
        await mock.setResponse(for: Self.cr("MR 0,005"),
                               response: Self.cr("MR 0,005,0145500000,5,2,0,0,0,1,08,08,005,00600000,0,1"))
        await mock.setResponse(for: Self.cr("MNA 005"), response: Self.cr("MNA 005,REPEATER"))
        // DCS number 005 is common_dcs_list[5] = 036; lockout 1 is the skip flag (th.c:2059).
        #expect(try await rig.getMemoryChannel(5)
                == MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm, name: "REPEATER", dcsCode: 36,
                                 duplexOffset: -600_000, skipScan: true))
    }

    @Test func thFamilyEmptyChannelIsSkipped() async throws {
        let (rig, mock) = try await make(.Kenwood.thF6A)
        await mock.setResponse(for: Self.cr("MR 0,007"), response: Self.cr("N"))
        let export = try await rig.exportMemoryChannels(7...7)
        #expect(export.skipped.map(\.number) == [7])
        #expect(export.channelSet.channels.isEmpty)
    }

    @Test func thFamilyWritesTheRecordAndTheName() async throws {
        let (rig, mock) = try await make(.Kenwood.thF6A)
        // Step 0 (5 kHz, the table's first entry), shift - (2), no tone or CTCSS (numbers 08),
        // DCS on with number 005 (036), FM, lockout right-aligned in 10 columns.
        let record = "MW 0,005,00145500000,0,2,0,0,0,1,08,08,005,000600000,0" + "        ,1"
        let name = "MNA 005,RPT"
        for command in [record, name] {
            await mock.setResponse(for: Self.cr(command), response: Self.cr(command))
        }
        try await rig.setMemoryChannel(MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm, name: "RPT",
                                                     dcsCode: 36, duplexOffset: -600_000, skipScan: true))
        #expect(await writes(mock) == [record + "\r", name + "\r"])
    }

    /// Hamlib's TH read and write disagree on the tone number by one (th.c:2113 vs
    /// th.c:2278), so a toned channel is refused rather than restored a step off.
    @Test func thFamilyRefusesTonesNamesTooLongAndSpecialChannelsBeforeIO() async throws {
        let (rig, mock) = try await make(.Kenwood.thF6A)
        for channel in [
            MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm, toneFrequency: 88.5),
            MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm, toneSqelchFrequency: 88.5),
            MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm, name: "NINECHARS"),
            MemoryChannel(number: 5, frequency: 145_500_000, mode: .dataFM),
            MemoryChannel(number: 400, frequency: 145_500_000, mode: .fm),
            MemoryChannel(number: 425, frequency: 145_500_000, mode: .fm, splitEnabled: true, txFrequency: 146_100_000),
        ] {
            await #expect(throws: RigError.self, "\(channel)") { try await rig.setMemoryChannel(channel) }
        }
        #expect(await writes(mock).isEmpty)
    }

    // MARK: - TM-D710 / TM-V71 (tmd710_get_channel)

    @Test(arguments: [RadioDefinition.Kenwood.tmD710, .Kenwood.tmV71])
    func tmReadsOnlyTheTonesThatAreOn(radio: RadioDefinition) async throws {
        let (rig, mock) = try await make(radio)
        // TONE on (08 = 88.5 Hz), TSQL off with number 08 in the record, shift +, offset 600 kHz.
        await mock.setResponse(for: Self.cr("ME 005"),
                               response: Self.cr("ME 005,0145500000,4,1,0,1,0,0,08,08,000,00600000,0,0145500000,0,0"))
        await mock.setResponse(for: Self.cr("MN 005"), response: Self.cr("MN 005,REPEATER"))
        #expect(try await rig.getMemoryChannel(5)
                == MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm, name: "REPEATER",
                                 toneFrequency: 88.5, duplexOffset: 600_000))
        #expect(try await rig.memoryChannelCount() == 200)
    }

    @Test func tmBlankChannelIsSkippedAndImportIsRefused() async throws {
        let (rig, mock) = try await make(.Kenwood.tmD710)
        await mock.setResponse(for: Self.cr("ME 007"), response: Self.cr("N"))
        let export = try await rig.exportMemoryChannels(7...7)
        #expect(export.skipped.map(\.number) == [7])

        await mock.reset()
        do {
            _ = try await rig.importMemoryChannels(MemoryChannelSet([Self.thd72Channel]))
            Issue.record("import should have thrown")
        } catch RigError.unsupportedOperation {
        }
        #expect(await writes(mock).isEmpty)
    }

    // MARK: - rigctld `h` on an empty channel

    /// kenwood_transaction turns the radio's `N` into RIG_ENAVAIL (kenwood.c:578-586),
    /// so `h` answers RPRT -11 on the TH-F6A and TM-D710, as it already did on the
    /// TH-D72. Through v1.6.0 these answered -8 (TH-F6A) and -9 (TM-D710).
    @Test(arguments: [(RadioDefinition.Kenwood.thF6A, "MR 0,007"), (.Kenwood.tmD710, "ME 007"),
                      (.Kenwood.thd72A, "ME 007")])
    func rigctldEmptyChannelIsNotAvailable(radio: RadioDefinition, request: String) async throws {
        let (rig, mock) = try await make(radio)
        await mock.setResponse(for: Self.cr(request), response: Self.cr("N"))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.getChannel(target: "7", readOnly: 1)).returnCode == .notSupported)
    }
}
