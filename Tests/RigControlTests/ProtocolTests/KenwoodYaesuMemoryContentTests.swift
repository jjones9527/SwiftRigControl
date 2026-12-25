import Foundation
import Testing
@testable import RigControl

/// `getMemoryChannel` / `setMemoryChannel` on the Kenwood HF and Yaesu newcat
/// backends, through their ports of Hamlib's `get_channel` / `set_channel`
/// (kenwood.c, ts2000.c, newcat.c at ba5c3640c). Mock-tested only.
@Suite struct KenwoodYaesuMemoryContentTests {

    private func make(_ radio: RadioDefinition, id: String) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("\(id);".utf8))
        return (rig, mock)
    }

    private func reply(_ mock: MockSerialTransport, _ command: String, _ response: String) async {
        await mock.setResponse(for: Data((command + ";").utf8), response: Data((response + ";").utf8))
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
    }

    /// One TS-2000 `MR` record: FM, lockout on, tone (type 1) number 08 = 88.5 Hz,
    /// shift `-` with a 600 kHz offset, name RPT.
    private static func ts2000Record(_ side: String, frequency: String = "00145500000") -> String {
        ["MR\(side)005", frequency, "4", "1", "1", "08", "00", "000", "0", "2", "000600000", "00", "0", "RPT"].joined()
    }

    private static let repeater = MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm, name: "RPT",
                                                toneFrequency: 88.5, duplexOffset: -600_000, skipScan: true)

    // MARK: - Kenwood TS-2000 (ts2000_get_channel / ts2000_set_channel)

    @Test func ts2000ReadsTheStoredChannelWithoutSelectingIt() async throws {
        let (rig, mock) = try await make(.Kenwood.ts2000, id: "ID019")
        await reply(mock, "MR0005", Self.ts2000Record("0"))
        await reply(mock, "MR1005", Self.ts2000Record("1"))
        #expect(try await rig.getMemoryChannel(5) == Self.repeater)
        #expect(await writes(mock) == ["MR0005;", "MR1005;"])
    }

    @Test func ts2000WritesTheRecordItReads() async throws {
        let (rig, mock) = try await make(.Kenwood.ts2000, id: "ID019")
        try await rig.setMemoryChannel(Self.repeater)
        // Tone 88.5 Hz is index 7, written 1-based; FM step 0 and scan group 0.
        let frame = ["MW0005", "00145500000", "4", "1", "1", "08", "00", "000", "0", "2", "000600000", "0", "0", "0", "RPT"]
        #expect(await writes(mock) == [frame.joined() + ";"])
    }

    @Test func ts2000EmptyChannelIsCommandFailed() async throws {
        let (rig, mock) = try await make(.Kenwood.ts2000, id: "ID019")
        await reply(mock, "MR0007", Self.ts2000Record("0", frequency: "00000000000").replacingOccurrences(of: "005", with: "007"))
        do {
            _ = try await rig.getMemoryChannel(7)
            Issue.record("expected commandFailed")
        } catch RigError.commandFailed {
        }
        #expect(await writes(mock) == ["MR0007;"])
    }

    @Test func ts2000RefusesWhatItsRecordCannotHoldBeforeIO() async throws {
        let (rig, mock) = try await make(.Kenwood.ts2000, id: "ID019")
        let refusals: [(MemoryChannel, String)] = [
            (MemoryChannel(number: 5, frequency: 14_074_000, mode: .usb, name: "EIGHTCHR"), "invalidParameter"),
            (MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm, toneFrequency: 88.5, toneSqelchFrequency: 88.5),
             "invalidParameter"),
            (MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm, toneFrequency: 77.7), "invalidParameter"),
            (MemoryChannel(number: 5, frequency: 14_074_000, mode: .usb, filterSelection: 1), "unsupportedOperation"),
            (MemoryChannel(number: 5, frequency: 14_074_000, mode: .dataUSB), "modeNotSupported"),
            (MemoryChannel(number: 300, frequency: 14_074_000, mode: .usb), "invalidParameter"),
        ]
        for (channel, expected) in refusals {
            do {
                try await rig.setMemoryChannel(channel)
                Issue.record("\(channel) was accepted")
            } catch let error as RigError {
                let name = switch error {
                case .invalidParameter: "invalidParameter"
                case .unsupportedOperation: "unsupportedOperation"
                case .modeNotSupported: "modeNotSupported"
                default: "\(error)"
                }
                #expect(name == expected, "\(channel)")
            }
        }
        #expect(await writes(mock).isEmpty)
    }

    // MARK: - Kenwood TS-690S (kenwood_get_channel / kenwood_set_channel)

    /// kenwood_set_channel writes zeros to the transmit side of a channel without
    /// split, and kenwood_get_channel then reports a split with a zero transmit
    /// frequency (kenwood.c:6673-6682); that reads back as no split.
    @Test func ts690SRoundTripsFrequencyModeAndSkip() async throws {
        let (rig, mock) = try await make(.Kenwood.ts690S, id: "ID006")
        let channel = MemoryChannel(number: 5, frequency: 7_074_000, mode: .lsb, skipScan: true)
        try await rig.setMemoryChannel(channel)
        let receive = ["MW0 05", "00007074000", "1", "1", "0", "00", " "].joined()
        let transmit = ["MW1 05", "00000000000", "0", "1", "0", "00", " "].joined()
        #expect(await writes(mock) == [receive + ";", transmit + ";"])

        await reply(mock, "MR0 05", receive.replacingOccurrences(of: "MW", with: "MR"))
        await reply(mock, "MR1 05", transmit.replacingOccurrences(of: "MW", with: "MR"))
        #expect(try await rig.getMemoryChannel(5) == channel)
    }

    @Test func ts690SStoresNoTone() async throws {
        let (rig, mock) = try await make(.Kenwood.ts690S, id: "ID006")
        let channel = MemoryChannel(number: 5, frequency: 29_620_000, mode: .fm, toneFrequency: 88.5)
        await #expect(throws: RigError.self) { try await rig.setMemoryChannel(channel) }
        #expect(await writes(mock).isEmpty)
    }

    // MARK: - Models without a content write or read

    // MARK: - TS-570D/S and TS-850S (kenwood_get_channel / ts570_set_channel / ts850_set_channel)

    /// With a split, ts570_set_channel writes two whole frames (ts570.c:726-736):
    /// `MW0 cc<freq:11><mode>0<tone flag><tone:2> ` and the same for the transmit side.
    @Test(arguments: ["TS-570D", "TS-850S"])
    func ts570FamilyWritesASplitChannel(model: String) async throws {
        let (rig, mock) = model == "TS-570D"
            ? try await make(.Kenwood.ts570D, id: "ID018") : try await make(.Kenwood.ts850S, id: "ID009")
        let channel = MemoryChannel(number: 5, frequency: 14_074_000, mode: .usb,
                                    splitEnabled: true, txFrequency: 14_174_000)
        try await rig.setMemoryChannel(channel)
        let receive = ["MW0 05", "00014074000", "2", "0", "0", "00", " "].joined()
        let transmit = ["MW1 05", "00014174000", "2", "0", "0", "00", " "].joined()
        #expect(await writes(mock) == [receive + ";", transmit + ";"])

        await reply(mock, "MR0 05", receive.replacingOccurrences(of: "MW", with: "MR"))
        await reply(mock, "MR1 05", transmit.replacingOccurrences(of: "MW", with: "MR"))
        #expect(try await rig.getMemoryChannel(5) == channel)
    }

    /// Without a split Hamlib's transmit frame ends at a NUL mode byte
    /// (`MW1 0500000000000;`, ts570.c:705, 736), so such a channel is refused.
    @Test func ts570DRefusesAChannelWithoutSplit() async throws {
        let (rig, mock) = try await make(.Kenwood.ts570D, id: "ID018")
        let channel = MemoryChannel(number: 5, frequency: 14_074_000, mode: .usb)
        let error = await #expect(throws: RigError.self) { try await rig.setMemoryChannel(channel) }
        guard case .unsupportedOperation? = error else { Issue.record("\(String(describing: error))"); return }
        #expect(await writes(mock).isEmpty)

        await reply(mock, "MR0 05", "MR0 0500014074000200" + "00 ")
        await reply(mock, "MR1 05", "MR1 0500014074000200" + "00 ")
        #expect(try await rig.getMemoryChannel(5) == channel)
    }

    /// The write numbers tones from 1 and the read from 0, so tones are refused; the
    /// lockout byte is always `0`; modes outside `mode_to_char` would be NUL.
    @Test func ts570SRefusesToneSkipAndUnknownModes() async throws {
        let (rig, mock) = try await make(.Kenwood.ts570S, id: "ID018")
        for channel in [
            MemoryChannel(number: 5, frequency: 29_620_000, mode: .fm, splitEnabled: true, txFrequency: 29_520_000,
                          toneFrequency: 88.5),
            MemoryChannel(number: 5, frequency: 14_074_000, mode: .usb, splitEnabled: true, txFrequency: 14_174_000,
                          skipScan: true),
            MemoryChannel(number: 5, frequency: 14_074_000, mode: .dataUSB, splitEnabled: true, txFrequency: 14_174_000),
        ] {
            await #expect(throws: RigError.self) { try await rig.setMemoryChannel(channel) }
        }
        #expect(await writes(mock).isEmpty)
    }

    /// Hamlib has no get_channel / set_channel for the TS-590SG. Through v1.6.0
    /// `setMemoryChannel` sent `MCnnn;` and `getMemoryChannel` read the VFO.
    @Test func ts590SGHasNoContentAccess() async throws {
        let (rig, mock) = try await make(.Kenwood.ts590SG, id: "ID023")
        let channel = MemoryChannel(number: 5, frequency: 14_074_000, mode: .usb)
        for error in [
            await #expect(throws: RigError.self) { try await rig.setMemoryChannel(channel) },
            await #expect(throws: RigError.self) { _ = try await rig.getMemoryChannel(5) },
        ] {
            guard case .unsupportedOperation? = error else { Issue.record("\(String(describing: error))"); continue }
        }
        #expect(await writes(mock).isEmpty)
    }

    // MARK: - Yaesu newcat (newcat_get_channel / newcat_set_channel)

    @Test func newcatReadsFrequencyModeAndToneAndDropsTheShift() async throws {
        // FT-991A: MT read, USB, CTCSS encode tone 05 (79.7 Hz), shift + (no offset in the record).
        let (rig, mock) = try await make(.Yaesu.ft991A, id: "ID0670")
        await reply(mock, "MT005", "MT005014074000+0000002120510")
        #expect(try await rig.getMemoryChannel(5)
                == MemoryChannel(number: 5, frequency: 14_074_000, mode: .usb, toneFrequency: 79.7))
        #expect(await writes(mock) == ["MT005;"])
    }

    @Test func newcatEmptyChannelIsCommandFailed() async throws {
        let (rig, mock) = try await make(.Yaesu.ft991A, id: "ID0670")
        await reply(mock, "MT009", "?")
        do {
            _ = try await rig.getMemoryChannel(9)
            Issue.record("expected commandFailed")
        } catch RigError.commandFailed {
        }
    }

    @Test func newcatWritesMWThenLeavesMemoryMode() async throws {
        let (rig, mock) = try await make(.Yaesu.ft991A, id: "ID0670")
        await reply(mock, "IF", "IF" + String(repeating: "0", count: 25))
        try await rig.setMemoryChannel(MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm, toneFrequency: 88.5))
        // No clarifier, FM = 4, VFO 0, encode tone (2) index 08, no shift.
        #expect(await writes(mock) == ["IF;", "MW005145500000+000000402080;", "VM;"])
    }

    @Test func newcatRefusesWhatItsRecordCannotHoldBeforeIO() async throws {
        let (rig, mock) = try await make(.Yaesu.ft991A, id: "ID0670")
        for channel in [
            MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm, duplexOffset: -600_000),
            MemoryChannel(number: 5, frequency: 14_074_000, mode: .usb, name: "FT8"),
            MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm, dcsCode: 23),
            MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm, toneFrequency: 77.7),
            MemoryChannel(number: 128, frequency: 14_074_000, mode: .usb),
        ] {
            await #expect(throws: RigError.self, "\(channel)") { try await rig.setMemoryChannel(channel) }
        }
        #expect(await writes(mock).isEmpty)
    }

    @Test func ftx1HasNoContentAccess() async throws {
        let (rig, mock) = try await make(.Yaesu.ftx1, id: "ID0840")
        await #expect(throws: RigError.self) { _ = try await rig.getMemoryChannel(5) }
        await #expect(throws: RigError.self) {
            try await rig.setMemoryChannel(MemoryChannel(number: 5, frequency: 14_074_000, mode: .usb))
        }
        #expect(await writes(mock).isEmpty)
    }

    // MARK: - Export and import

    @Test func newcatExportSkipsTheEmptyChannel() async throws {
        let (rig, mock) = try await make(.Yaesu.ft991A, id: "ID0670")
        await reply(mock, "MT008", "MT008014074000+0000002100000")
        await reply(mock, "MT009", "?")
        let export = try await rig.exportMemoryChannels(8...9)
        #expect(export.channelSet.channels.map(\.number) == [8])
        #expect(export.skipped.map(\.number) == [9])
    }

    /// The TS-570 writes split channels only, so its import refuses the repeater
    /// channel (no split, a tone) per channel, before its I/O, after writing the split one.
    @Test func ts2000ImportWritesAndTS570ImportRefusesWhatItCannotWrite() async throws {
        let (ts2000, mock2000) = try await make(.Kenwood.ts2000, id: "ID019")
        let report = try await ts2000.importMemoryChannels(MemoryChannelSet([Self.repeater]))
        #expect(report.written == [5])
        #expect(await writes(mock2000).count == 1)

        let (ts570, mock570) = try await make(.Kenwood.ts570D, id: "ID018")
        let split = MemoryChannel(number: 4, frequency: 14_074_000, mode: .usb, splitEnabled: true, txFrequency: 14_174_000)
        let report570 = try await ts570.importMemoryChannels(MemoryChannelSet([split, Self.repeater]))
        #expect(report570.written == [4])
        #expect(report570.failed.map(\.number) == [5])
        #expect(await writes(mock570).count == 2)
    }
}
