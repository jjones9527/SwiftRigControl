import Foundation
import Testing
@testable import RigControl

/// CHIRP-compatible generic CSV import and export for `MemoryChannelSet`.
@Suite struct MemoryChannelSetCSVTests {

    private static let header = MemoryChannelSet.csvColumns.joined(separator: ",")

    /// Channels whose every field the CSV form carries.
    private static let representable = MemoryChannelSet([
        MemoryChannel(number: 0, frequency: 146_520_000, mode: .fm, name: "Calling, \"main\""),
        MemoryChannel(number: 1, frequency: 146_940_000, mode: .fm, name: "W1AW RPT",
                      toneFrequency: 100.0, duplexOffset: -600_000),
        MemoryChannel(number: 2, frequency: 442_100_000, mode: .fm, toneSqelchFrequency: 123.0,
                      duplexOffset: 5_000_000, skipScan: true),
        MemoryChannel(number: 3, frequency: 145_200_000, mode: .fmN, toneFrequency: 67.0,
                      toneSqelchFrequency: 254.1, crossToneMode: .toneToTone),
        MemoryChannel(number: 4, frequency: 446_000_000, mode: .fm, dcsCode: 754),
        MemoryChannel(number: 5, frequency: 14_195_000, mode: .usb, name: "DX\r\nsplit",
                      splitEnabled: true, txFrequency: 14_225_000),
        MemoryChannel(number: 6, frequency: 7_030_000, mode: .cwR),
        MemoryChannel(number: 7, frequency: 1_296_100_000, mode: .lsb),
        MemoryChannel(number: 8, frequency: 145_375_000, mode: .dstar, name: "D-STAR"),
        MemoryChannel(number: 9, frequency: 439_500_000, mode: .c4fm),
        MemoryChannel(number: 10, frequency: 162_550_000, mode: .wfm, name: "WX"),
        MemoryChannel(number: 11, frequency: 118_000_000, mode: .amN),
        MemoryChannel(number: 12, frequency: 14_080_000, mode: .rttyR),
    ])

    // MARK: - Export

    @Test func exportWritesTheChirpHeaderAndRows() {
        let set = MemoryChannelSet([
            Self.representable[0]!, Self.representable[1]!, Self.representable[4]!, Self.representable[5]!,
        ])
        #expect(set.csvString() == [
            Self.header,
            #"0,"Calling, ""main""",146.520000,,0.000000,,88.5,88.5,023,NN,023,Tone->Tone,FM,5.00,,,,,,,"#,
            "1,W1AW RPT,146.940000,-,0.600000,Tone,100.0,88.5,023,NN,023,Tone->Tone,FM,5.00,,,,,,,",
            "4,,446.000000,,0.000000,DTCS,88.5,88.5,754,NN,754,Tone->Tone,FM,5.00,,,,,,,",
            "5,\"DX\r\nsplit\",14.195000,split,14.225000,,88.5,88.5,023,NN,023,Tone->Tone,USB,5.00,,,,,,,",
        ].joined(separator: "\r\n") + "\r\n")
    }

    @Test func exportWritesToneSquelchCrossAndSkip() {
        let csv = MemoryChannelSet([Self.representable[2]!, Self.representable[3]!]).csvString()
        let rows = csv.components(separatedBy: "\r\n")
        #expect(rows[1] == "2,,442.100000,+,5.000000,TSQL,88.5,123.0,023,NN,023,Tone->Tone,FM,5.00,S,,,,,,")
        #expect(rows[2] == "3,,145.200000,,0.000000,Cross,67.0,254.1,023,NN,023,Tone->Tone,NFM,5.00,,,,,,,")
    }

    @Test func emptySetIsJustTheHeader() {
        #expect(MemoryChannelSet().csvString() == Self.header + "\r\n")
    }

    @Test func modesWithoutAChirpNameUseTheNearestOne() throws {
        let modes: [(Mode, String)] = [
            (.dataUSB, "USB"), (.dataUSB2, "USB"), (.dataLSB3, "LSB"), (.dataFM, "FM"), (.dataFMN, "NFM"),
            (.dataAM, "AM"), (.amSync, "AM"), (.psk, "DIG"), (.pskR, "DIG"), (.dpmr, "DIG"),
            (.nxdnVN, "DIG"), (.nxdnN, "DIG"), (.dcr, "DIG"), (.p25, "P25"),
        ]
        for (mode, name) in modes {
            let csv = MemoryChannelSet([MemoryChannel(number: 1, frequency: 14_070_000, mode: mode)]).csvString()
            let row = csv.components(separatedBy: "\r\n")[1].components(separatedBy: ",")
            #expect(row[12] == name, "\(mode)")
        }
        // Every mode has a name.
        for mode in Mode.allCases { #expect(!CSVModeNames.name(for: mode).isEmpty) }
    }

    @Test func fieldsTheFormatCannotCarryAreDropped() throws {
        let channel = MemoryChannel(
            number: 1, frequency: 14_074_000, mode: .dataUSB, lockout: true, filterSelection: 2,
            dataMode: true, powerLevel: 50)
        let back = try MemoryChannelSet(csv: MemoryChannelSet([channel]).csvString())
        #expect(back[1] == MemoryChannel(number: 1, frequency: 14_074_000, mode: .usb))
    }

    // MARK: - Round trip

    @Test func representableChannelsRoundTrip() throws {
        let result = try MemoryChannelSet.importCSV(Self.representable.csvString())
        #expect(result.skippedRows.isEmpty)
        #expect(result.warnings.isEmpty)
        #expect(result.channelSet == Self.representable)
    }

    // MARK: - Import: CHIRP-style file

    /// Shaped like a CHIRP "Export to CSV" of a dual-band handheld.
    private static let chirpFixture = """
        Location,Name,Frequency,Duplex,Offset,Tone,rToneFreq,cToneFreq,DtcsCode,DtcsPolarity,RxDtcsCode,CrossMode,Mode,TStep,Skip,Power,Comment,URCALL,RPT1CALL,RPT2CALL,DVCODE
        0,CALL,146.520000,,0.600000,,88.5,88.5,023,NN,023,Tone->Tone,FM,5.00,,5.0W,National simplex,,,,
        1,K1ABC,147.120000,+,0.600000,Tone,103.5,88.5,023,NN,023,Tone->Tone,FM,5.00,,5.0W,,,,,
        2,UHF RPT,444.950000,+,5.000000,TSQL,88.5,131.8,023,NN,023,Tone->Tone,NFM,12.50,S,1.0W,,,,,
        3,DCS RPT,145.310000,-,0.600000,DTCS,88.5,88.5,244,NN,244,Tone->Tone,FM,5.00,,5.0W,,,,,
        4,NOAA 1,162.550000,off,0.000000,,88.5,88.5,023,NN,023,Tone->Tone,FM,25.00,,5.0W,,,,,
        5,DMR,441.000000,,0.000000,,88.5,88.5,023,NN,023,Tone->Tone,DMR,12.50,,5.0W,,,,,
        6,ISS APRS,145.825000,,0.000000,,88.5,88.5,023,NN,023,Tone->Tone,PKT,5.00,,5.0W,,,,,
        7,Air,121.500000,,0.000000,,88.5,88.5,023,NN,023,Tone->Tone,AM,25.00,P,5.0W,,,,,
        8,Reverse,146.700000,-,0.600000,TSQL-R,88.5,100.0,023,NN,023,Tone->Tone,FM,5.00,,5.0W,,,,,
        9,DCS RN,145.410000,-,0.600000,DTCS,88.5,88.5,023,RN,025,Tone->Tone,FM,5.00,,5.0W,,,,,
        10,REF001C,145.670000,-,0.600000,,88.5,88.5,023,NN,023,Tone->Tone,DV,5.00,,5.0W,,CQCQCQ,W1AW  B,W1AW  G,
        """

    @Test func chirpExportImportsWithNotes() throws {
        let result = try MemoryChannelSet.importCSV(Self.chirpFixture)
        let set = result.channelSet

        #expect(set.numbers == [0, 1, 2, 3, 4, 6, 7, 8, 9, 10])
        #expect(set[0] == MemoryChannel(number: 0, frequency: 146_520_000, mode: .fm, name: "CALL"))
        #expect(set[1] == MemoryChannel(number: 1, frequency: 147_120_000, mode: .fm, name: "K1ABC",
                                        toneFrequency: 103.5, duplexOffset: 600_000))
        #expect(set[2] == MemoryChannel(number: 2, frequency: 444_950_000, mode: .fmN, name: "UHF RPT",
                                        toneSqelchFrequency: 131.8, duplexOffset: 5_000_000, skipScan: true))
        #expect(set[3] == MemoryChannel(number: 3, frequency: 145_310_000, mode: .fm, name: "DCS RPT",
                                        dcsCode: 244, duplexOffset: -600_000))
        #expect(set[4] == MemoryChannel(number: 4, frequency: 162_550_000, mode: .fm, name: "NOAA 1"))
        #expect(set[6]?.mode == .dataFM)
        #expect(set[7]?.skipScan == nil)
        #expect(set[8]?.toneSqelchFrequency == nil)
        #expect(set[9]?.dcsCode == 23)
        #expect(set[10]?.mode == .dstar)

        #expect(result.skippedRows == [
            MemoryChannelCSVIssue(line: 7, location: 5, message: "Mode \"DMR\" has no SwiftRigControl equivalent"),
        ])
        #expect(result.warnings.map(\.location) == [4, 6, 7, 8, 9, 9])
        #expect(result.warnings.map(\.line) == [6, 8, 9, 10, 11, 11])
        #expect(result.warnings[0].message == "Duplex off (transmit inhibit) dropped")
        #expect(result.warnings[1].message == "Mode PKT imported as DATA-FM")
        #expect(result.warnings[3].message == "Tone mode \"TSQL-R\" dropped")
    }

    @Test func strictInitRefusesAFileWithASkippedRow() {
        #expect(throws: MemoryChannelCSVError.rowSkipped(
            MemoryChannelCSVIssue(line: 7, location: 5, message: "Mode \"DMR\" has no SwiftRigControl equivalent"))
        ) {
            try MemoryChannelSet(csv: Self.chirpFixture)
        }
    }

    // MARK: - Import: layout and quoting

    @Test func columnsAreFoundByNameAndExtrasIgnored() throws {
        let csv = "Mode,Extra,frequency,LOCATION,Name\nUSB,whatever,14.074,3,FT8\n"
        let set = try MemoryChannelSet(csv: csv)
        #expect(set.channels == [MemoryChannel(number: 3, frequency: 14_074_000, mode: .usb, name: "FT8")])
    }

    @Test func missingRequiredColumnsThrow() {
        #expect(throws: MemoryChannelCSVError.missingColumns(["Mode"])) {
            try MemoryChannelSet.importCSV("Location,Frequency\n1,14.0\n")
        }
        #expect(throws: MemoryChannelCSVError.missingColumns(["Location", "Frequency", "Mode"])) {
            try MemoryChannelSet.importCSV("")
        }
    }

    @Test func quotingBOMAndLineEndings() throws {
        let csv = "\u{FEFF}Location,Name,Frequency,Mode\r\n"
            + "1,\"a, b\",14.000000,USB\r\n"
            + "\n"
            + "2,\"say \"\"hi\"\"\",7.000000,LSB\n"
            + "3,\"two\r\nlines\",3.500000,CW\r"
            + "4,\"\",1.800000,CW"
        let result = try MemoryChannelSet.importCSV(csv)
        #expect(result.skippedRows.isEmpty)
        let set = result.channelSet
        #expect(set[1]?.name == "a, b")
        #expect(set[2]?.name == "say \"hi\"")
        #expect(set[3]?.name == "two\r\nlines")
        #expect(set[4]?.name == nil)
        #expect(set[4]?.frequency == 1_800_000)
    }

    @Test func lineNumbersCountLineBreaksInsideQuotes() throws {
        let csv = "Location,Name,Frequency,Mode\n1,\"x\ny\",14.0,USB\n2,,bad,USB\n"
        let result = try MemoryChannelSet.importCSV(csv)
        #expect(result.skippedRows.map(\.line) == [4])
    }

    @Test func unterminatedQuoteThrows() {
        #expect(throws: MemoryChannelCSVError.unterminatedQuote(line: 2)) {
            try MemoryChannelSet.importCSV("Location,Name,Frequency,Mode\n1,\"open,14.0,USB\n")
        }
    }

    @Test func shortRowsReadMissingFieldsAsEmpty() throws {
        let set = try MemoryChannelSet(csv: "Location,Frequency,Mode,Name,Tone\n1,14.0,USB\n")
        #expect(set[1] == MemoryChannel(number: 1, frequency: 14_000_000, mode: .usb))
    }

    // MARK: - Import: rejected and approximated rows

    @Test func badRowsAreSkippedWithReasons() throws {
        let csv = """
            Location,Frequency,Mode,Duplex,Offset
            x,14.0,USB,,
            1,-14.0,USB,,
            2,14.0,Auto,,
            3,14.0,USB,+,abc
            4,0,USB,,
            5,14.0,USB,,
            5,7.0,LSB,,
            """
        let result = try MemoryChannelSet.importCSV(csv)
        #expect(result.channelSet.numbers == [5])
        #expect(result.channelSet[5]?.frequency == 14_000_000)
        #expect(result.skippedRows.map(\.message) == [
            "Location \"x\" is not a channel number",
            "Frequency \"-14.0\" is not a frequency in MHz",
            "Mode \"Auto\" has no SwiftRigControl equivalent",
            "Offset \"abc\" is not a frequency in MHz",
            "Frequency \"0\" is not a frequency in MHz",
            "Location 5 repeats an earlier row",
        ])
        #expect(result.skippedRows.map(\.location) == [nil, 1, 2, 3, 4, 5])
    }

    @Test func approximatedModesWarn() throws {
        let csv = "Location,Frequency,Mode\n1,14.07,DIG\n2,7.03,NCW\n3,7.04,NCWR\n4,14.08,FSK\n"
        let result = try MemoryChannelSet.importCSV(csv)
        #expect(result.channelSet.channels.map(\.mode) == [.dataUSB, .cw, .cwR, .rtty])
        #expect(result.warnings.map(\.location) == [1, 2, 3])
    }

    @Test func crossModes() throws {
        let csv = """
            Location,Frequency,Mode,Tone,rToneFreq,cToneFreq,CrossMode
            1,146.0,FM,Cross,100.0,110.9,Tone->
            2,146.0,FM,Cross,100.0,110.9,->Tone
            3,146.0,FM,Cross,100.0,110.9,DTCS->Tone
            4,146.0,FM,Tone,abc,88.5,Tone->Tone
            """
        let result = try MemoryChannelSet.importCSV(csv)
        let set = result.channelSet
        #expect(set[1]?.toneFrequency == 100.0 && set[1]?.toneSqelchFrequency == nil)
        #expect(set[2]?.toneFrequency == nil && set[2]?.toneSqelchFrequency == 110.9)
        #expect(set[3]?.hasTone == false)
        #expect(set[4]?.hasTone == false)
        #expect(set[2]?.crossToneMode == nil)
        #expect(result.warnings.map(\.message) == [
            "Cross mode ->Tone imported as TSQL (the tone is also sent)",
            "DtcsCode \"\" is not a code; tone dropped",
            "rToneFreq \"abc\" is not a tone; tone dropped",
        ])
    }

    // MARK: - Number formatting

    @Test func megahertzTextIsExact() {
        #expect(CSVText.megahertz(146_520_000) == "146.520000")
        #expect(CSVText.megahertz(1_800_001) == "1.800001")
        #expect(CSVText.megahertz(0) == "0.000000")
        #expect(CSVText.hertz("146.52") == 146_520_000)
        #expect(CSVText.hertz("146") == 146_000_000)
        #expect(CSVText.hertz(".5") == 500_000)
        #expect(CSVText.hertz("10489.550000") == 10_489_550_000)
        #expect(CSVText.hertz("146.5200005") == 146_520_001)
        #expect(CSVText.hertz("146.5200004") == 146_520_000)
        for bad in ["", ".", "1.2.3", "-1", "1e6", "١٤٦", " 1"] { #expect(CSVText.hertz(bad) == nil, "\(bad)") }
    }
}
