import Foundation
import Testing
@testable import RigControl

/// `MemoryChannel.crossToneMode`: validation, coding, Hamlib `channel_t`
/// mapping (thd74.c:2234 at ba5c3640c), JSON and CHIRP CSV.
@Suite struct MemoryCrossToneTests {

    /// One channel per cross mode, each with exactly the values it names.
    static let crossChannels: [MemoryChannel] = [
        MemoryChannel(number: 1, frequency: 146_745_000, mode: .fm, dcsCode: 23, crossToneMode: .dcsTransmitOnly),
        MemoryChannel(number: 2, frequency: 146_745_000, mode: .fm, toneFrequency: 110.9, dcsCode: 23,
                      crossToneMode: .toneToDCS, duplexOffset: -600_000),
        MemoryChannel(number: 3, frequency: 442_100_000, mode: .fm, toneSqelchFrequency: 123.0, dcsCode: 754,
                      crossToneMode: .dcsToTone, duplexOffset: 5_000_000),
        MemoryChannel(number: 4, frequency: 145_200_000, mode: .fmN, toneFrequency: 67.0,
                      toneSqelchFrequency: 254.1, crossToneMode: .toneToTone),
    ]

    // MARK: - Model

    @Test func validateAcceptsCompleteCrossTonesAndRefusesOthers() throws {
        let caps = RadioDefinition.Icom.ic9700().capabilities
        for channel in Self.crossChannels { try channel.validate(for: caps) }
        let incomplete = MemoryChannel(number: 1, frequency: 146_745_000, mode: .fm, toneFrequency: 110.9,
                                       crossToneMode: .toneToDCS)
        #expect(throws: RigError.invalidParameter("Cross tone mode toneToDCS uses exactly toneFrequency and dcsCode")) {
            try incomplete.validate(for: caps)
        }
        let surplus = MemoryChannel(number: 1, frequency: 146_745_000, mode: .fm, toneFrequency: 110.9,
                                    dcsCode: 23, crossToneMode: .dcsTransmitOnly)
        #expect(throws: RigError.self) { try surplus.validate(for: caps) }
    }

    /// JSON written before the field existed still decodes; a channel without
    /// it encodes and compares as before.
    @Test func codingIsBackwardCompatible() throws {
        let legacy = #"{"number":1,"frequency":146520000,"mode":"FM","toneFrequency":100}"#
        let decoded = try JSONDecoder().decode(MemoryChannel.self, from: Data(legacy.utf8))
        #expect(decoded == MemoryChannel(number: 1, frequency: 146_520_000, mode: .fm, toneFrequency: 100))
        #expect(decoded.crossToneMode == nil)
        let encoded = String(decoding: try JSONEncoder().encode(decoded), as: UTF8.self)
        #expect(!encoded.contains("crossToneMode"))

        let cross = Self.crossChannels[1]
        #expect(try JSONDecoder().decode(MemoryChannel.self, from: JSONEncoder().encode(cross)) == cross)
        #expect(cross != MemoryChannel(number: 2, frequency: 146_745_000, mode: .fm, toneFrequency: 110.9,
                                       dcsCode: 23, duplexOffset: -600_000))
    }

    // MARK: - Hamlib channel_t

    /// `thd74_channel_tones` fills the four fields per cross selector; read with
    /// `crossTones`, each pattern is its mode.
    @Test func nativeCrossPatternsReadAsCrossModes() throws {
        func native(_ tone: Int, _ squelch: Int, _ code: Int, _ codeSquelch: Int) -> NativeChannel {
            var channel = NativeChannel(number: 1, frequency: 146_745_000, mode: "FM")
            (channel.ctcssTone, channel.ctcssSquelch, channel.dcsCode, channel.dcsSquelch) = (tone, squelch, code, codeSquelch)
            return channel
        }
        let cases: [(NativeChannel, CrossToneMode?)] = [
            (native(0, 0, 23, 0), .dcsTransmitOnly),     // selector 0
            (native(1109, 0, 0, 23), .toneToDCS),        // selector 1
            (native(0, 1230, 754, 0), .dcsToTone),       // selector 2
            (native(670, 2541, 0, 0), .toneToTone),      // selector 3
            (native(1109, 0, 0, 0), nil),                // TONE
            (native(0, 1230, 0, 0), nil),                // CTCSS (TSQL)
            (native(0, 0, 23, 23), nil),                 // DCS
            (native(0, 0, 0, 0), nil),
        ]
        for (record, expected) in cases {
            let channel = try MemoryChannel(native: record, crossTones: true)
            #expect(channel.crossToneMode == expected, "\(record)")
            try channel.validateCrossTone()
        }
        let toneToDCS = try MemoryChannel(native: cases[1].0, crossTones: true)
        #expect(toneToDCS.toneFrequency == 110.9 && toneToDCS.dcsCode == 23 && toneToDCS.toneSqelchFrequency == nil)

        // Other backends fill the fields independently (thd72 sets only dcs_code
        // for DCS), so without `crossTones` nothing reads as cross.
        for (record, _) in cases { #expect(try MemoryChannel(native: record).crossToneMode == nil) }
        #expect(try MemoryChannel(native: native(0, 0, 23, 0)).dcsCode == 23)
    }

    /// A TH-D74 `ME` record with cross on, selector 1 (TONE(T)/DCS(R)), tone
    /// index 08 (88.5 Hz) and DCS index 000 (023) reads as `.toneToDCS`; the
    /// same tone fields on a TH-D72 record would not be read as cross.
    @Test(arguments: [RadioDefinition.Kenwood.thd74, .Kenwood.thd75])
    func thd74ReadsCrossSelectors(radio: RadioDefinition) async throws {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let record = "ME 005,0145500000,0000600000,5,5,0,0,0,0,0,0,1,0,0,2,08,08,000,1,CQCQCQ,0,00,0"
        await mock.setResponse(for: Data("ME 005\r".utf8), response: Data((record + "\r").utf8))
        #expect(try await rig.getMemoryChannel(5) == MemoryChannel(
            number: 5, frequency: 145_500_000, mode: .fm, toneFrequency: 88.5, dcsCode: 23,
            crossToneMode: .toneToDCS, duplexOffset: -600_000))
    }

    /// No native writer stores a cross tone: refused before building a record.
    @Test func nativeWriteRefusesCrossTones() {
        let storage = NativeChannelStorage(modes: ["FM"], ctcssTones: [670, 1109, 1230, 2541],
                                           ctcssSquelchTones: [670, 1109, 1230, 2541], dcsCodes: [23, 754],
                                           maxDuplexOffset: 10_000_000)
        for channel in Self.crossChannels {
            #expect(throws: RigError.unsupportedOperation("TS-2000 memory channels cannot store cross tone")) {
                _ = try channel.nativeChannel(storing: storage, radio: "TS-2000")
            }
        }
    }

    // MARK: - MemoryChannelSet

    @Test func jsonCarriesTheCrossMode() throws {
        let set = MemoryChannelSet(Self.crossChannels)
        let json = String(decoding: try set.jsonData(), as: UTF8.self)
        #expect(json.contains(#""crossToneMode" : "toneToDCS""#))
        #expect(try MemoryChannelSet(jsonData: set.jsonData()) == set)
        let unknown = json.replacingOccurrences(of: "\"toneToDCS\"", with: "\"toneToNowhere\"")
        #expect(throws: DecodingError.self) { _ = try MemoryChannelSet(jsonData: Data(unknown.utf8)) }
    }

    @Test func diffReportsTheCrossMode() {
        let plain = MemoryChannel(number: 4, frequency: 145_200_000, mode: .fmN, toneFrequency: 67.0,
                                  toneSqelchFrequency: 254.1)
        let diff = MemoryChannelSet([plain]).diff(to: MemoryChannelSet([Self.crossChannels[3]]))
        #expect(diff.changed.map(\.fields) == [[.crossToneMode]])
    }

    // MARK: - CHIRP CSV

    @Test func csvWritesChirpCrossModes() {
        let rows = MemoryChannelSet(Self.crossChannels).csvString().components(separatedBy: "\r\n")
        #expect(rows[1] == "1,,146.745000,,0.000000,Cross,88.5,88.5,023,NN,023,DTCS->,FM,5.00,,,,,,,")
        #expect(rows[2] == "2,,146.745000,-,0.600000,Cross,110.9,88.5,023,NN,023,Tone->DTCS,FM,5.00,,,,,,,")
        #expect(rows[3] == "3,,442.100000,+,5.000000,Cross,88.5,123.0,754,NN,754,DTCS->Tone,FM,5.00,,,,,,,")
        #expect(rows[4] == "4,,145.200000,,0.000000,Cross,67.0,254.1,023,NN,023,Tone->Tone,NFM,5.00,,,,,,,")
    }

    @Test func csvRoundTripsEveryCrossMode() throws {
        let set = MemoryChannelSet(Self.crossChannels)
        let result = try MemoryChannelSet.importCSV(set.csvString())
        #expect(result.skippedRows.isEmpty && result.warnings.isEmpty)
        #expect(result.channelSet == set)
    }

    /// CHIRP keeps the receive code in RxDtcsCode and the transmit code in DtcsCode.
    @Test func csvReadsChirpCrossRows() throws {
        let csv = """
            Location,Frequency,Mode,Tone,rToneFreq,cToneFreq,DtcsCode,DtcsPolarity,RxDtcsCode,CrossMode
            1,146.0,FM,Cross,100.0,110.9,071,NN,245,Tone->DTCS
            2,146.0,FM,Cross,100.0,110.9,071,NN,245,DTCS->Tone
            3,146.0,FM,Cross,100.0,110.9,071,NN,245,DTCS->
            4,146.0,FM,Cross,100.0,110.9,071,NN,245,->DTCS
            5,146.0,FM,Cross,100.0,110.9,071,NN,071,DTCS->DTCS
            6,146.0,FM,Cross,100.0,110.9,071,RN,245,Tone->DTCS
            """
        let result = try MemoryChannelSet.importCSV(csv)
        let set = result.channelSet
        #expect(set[1] == MemoryChannel(number: 1, frequency: 146_000_000, mode: .fm, toneFrequency: 100.0,
                                        dcsCode: 245, crossToneMode: .toneToDCS))
        #expect(set[2] == MemoryChannel(number: 2, frequency: 146_000_000, mode: .fm, toneSqelchFrequency: 110.9,
                                        dcsCode: 71, crossToneMode: .dcsToTone))
        #expect(set[3] == MemoryChannel(number: 3, frequency: 146_000_000, mode: .fm, dcsCode: 71,
                                        crossToneMode: .dcsTransmitOnly))
        #expect(set[4]?.hasTone == false)
        #expect(set[5] == MemoryChannel(number: 5, frequency: 146_000_000, mode: .fm, dcsCode: 71))
        #expect(set[6]?.crossToneMode == .toneToDCS)
        #expect(result.warnings.map(\.location) == [4, 6])
        #expect(result.warnings.map(\.message) == ["Cross mode \"->DTCS\" dropped", "DCS polarity RN dropped"])
    }

    /// A cross row missing one of its values imports without any tone rather
    /// than with one direction.
    @Test func csvDropsAnIncompleteCrossRowWhole() throws {
        let csv = """
            Location,Frequency,Mode,Tone,rToneFreq,cToneFreq,DtcsCode,RxDtcsCode,CrossMode
            1,146.0,FM,Cross,100.0,110.9,071,abc,Tone->DTCS
            """
        let result = try MemoryChannelSet.importCSV(csv)
        #expect(result.channelSet[1] == MemoryChannel(number: 1, frequency: 146_000_000, mode: .fm))
        #expect(result.warnings.map(\.message) == ["RxDtcsCode \"abc\" is not a code; tone dropped"])
    }
}
