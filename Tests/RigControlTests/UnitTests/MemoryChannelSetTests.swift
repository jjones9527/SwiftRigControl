import Foundation
import Testing
@testable import RigControl

/// `MemoryChannelSet`: construction, the versioned JSON file format (pinned
/// byte for byte so it cannot drift), and decoding rules.
@Suite struct MemoryChannelSetTests {

    static let ft8 = MemoryChannel(number: 1, frequency: 14_074_000, mode: .dataUSB, name: "20m FT8",
                                   filterSelection: 1, dataMode: true)
    static let repeater = MemoryChannel(number: 12, frequency: 146_940_000, mode: .fm, name: "RPT",
                                        splitEnabled: false, txFrequency: 146_340_000, toneFrequency: 88.5,
                                        toneSqelchFrequency: 100.0, dcsCode: 23, duplexOffset: -600_000,
                                        skipScan: true, lockout: false, powerLevel: 50)
    static let bare = MemoryChannel(number: 3, frequency: 7_074_000, mode: .usb)

    // MARK: - Construction

    @Test func channelsAreOrderedByNumberAndLaterDuplicateWins() {
        let replacement = MemoryChannel(number: 1, frequency: 14_080_000, mode: .usb)
        let set = MemoryChannelSet([Self.repeater, Self.ft8, Self.bare, replacement])
        #expect(set.numbers == [1, 3, 12])
        #expect(set.channels.map(\.number) == [1, 3, 12])
        #expect(set[1] == replacement)
        #expect(set[2] == nil)
        #expect(set.count == 3)
        #expect(!set.isEmpty)
        #expect(MemoryChannelSet().isEmpty)
    }

    @Test func insertReplacesAndRemoveReturnsTheChannel() {
        var set = MemoryChannelSet([Self.ft8])
        #expect(set.insert(Self.bare) == nil)
        let replacement = MemoryChannel(number: 1, frequency: 14_080_000, mode: .usb)
        #expect(set.insert(replacement) == Self.ft8)
        #expect(set.removeChannel(3) == Self.bare)
        #expect(set.removeChannel(3) == nil)
        #expect(set.channels == [replacement])
    }

    // MARK: - JSON

    @Test func roundTripsEveryField() throws {
        let set = MemoryChannelSet([Self.ft8, Self.repeater, Self.bare], radioName: "Icom IC-7600")
        let decoded = try MemoryChannelSet(jsonData: set.jsonData())
        #expect(decoded == set)
        #expect(decoded.radioName == "Icom IC-7600")
        #expect(decoded[12]?.toneSqelchFrequency == 100.0)

        // Also through a plain JSONEncoder / JSONDecoder.
        let plain = try JSONDecoder().decode(MemoryChannelSet.self, from: JSONEncoder().encode(set))
        #expect(plain == set)
    }

    @Test func roundTripsEveryMode() throws {
        let set = MemoryChannelSet(Mode.allCases.enumerated().map {
            MemoryChannel(number: $0.offset, frequency: 14_000_000, mode: $0.element)
        })
        #expect(try MemoryChannelSet(jsonData: set.jsonData()) == set)
    }

    /// The file format. A change here is a format change: keep old files
    /// readable, and bump `formatVersion` only for an incompatible one.
    static let golden = """
    {
      "channels" : [
        {
          "dataMode" : true,
          "filterSelection" : 1,
          "frequency" : 14074000,
          "mode" : "DATA-USB",
          "name" : "20m FT8",
          "number" : 1
        },
        {
          "frequency" : 7074000,
          "mode" : "USB",
          "number" : 3
        },
        {
          "dcsCode" : 23,
          "duplexOffset" : -600000,
          "frequency" : 146940000,
          "lockout" : false,
          "mode" : "FM",
          "name" : "RPT",
          "number" : 12,
          "powerLevel" : 50,
          "skipScan" : true,
          "splitEnabled" : false,
          "toneFrequency" : 88.5,
          "toneSquelchFrequency" : 100,
          "txFrequency" : 146340000
        }
      ],
      "formatVersion" : 1,
      "radioName" : "Icom IC-7600"
    }
    """

    @Test func jsonShapeIsPinned() throws {
        let set = MemoryChannelSet([Self.repeater, Self.bare, Self.ft8], radioName: "Icom IC-7600")
        #expect(String(decoding: try set.jsonData(), as: UTF8.self) == Self.golden)
        #expect(try MemoryChannelSet(jsonData: Data(Self.golden.utf8)) == set)
    }

    @Test func emptySetWithoutRadioNameOmitsTheKey() throws {
        let json = String(decoding: try MemoryChannelSet().jsonData(), as: UTF8.self)
        #expect(!json.contains("radioName"))
        #expect(json.contains("\"formatVersion\" : 1"))
        #expect(try MemoryChannelSet(jsonData: Data(json.utf8)) == MemoryChannelSet())
    }

    @Test func unknownKeysAreIgnored() throws {
        let json = """
        {"formatVersion": 1, "exportedBy": "a later release", "channels": [
          {"number": 5, "frequency": 3573000, "mode": "USB", "bank": 2, "tuningStep": 100}
        ]}
        """
        let set = try MemoryChannelSet(jsonData: Data(json.utf8))
        #expect(set.channels == [MemoryChannel(number: 5, frequency: 3_573_000, mode: .usb)])
        #expect(set.radioName == nil)
    }

    @Test(arguments: [
        #"{"channels": []}"#,                                   // no version
        #"{"formatVersion": 2, "channels": []}"#,               // newer version
        #"{"formatVersion": 0, "channels": []}"#,               // never written
        #"{"formatVersion": 1}"#,                               // no channels
        #"{"formatVersion": 1, "channels": [{"number": 1, "frequency": 7000000, "mode": "SSTV"}]}"#,
        #"{"formatVersion": 1, "channels": [{"number": 1, "frequency": 7000000}]}"#,
        #"{"formatVersion": 1, "channels": [{"number": 1, "frequency": -5, "mode": "USB"}]}"#,
        #"{"formatVersion": 1, "channels": [{"number": 1, "frequency": 7000000, "mode": "USB"},"#
            + #"{"number": 1, "frequency": 7100000, "mode": "LSB"}]}"#,
    ])
    func rejectsFilesItCannotRead(_ json: String) {
        #expect(throws: DecodingError.self) { try MemoryChannelSet(jsonData: Data(json.utf8)) }
    }

    @Test func memoryChannelKeepsItsOwnCodable() throws {
        // MemoryChannel's synthesized Codable (property-name keys) is unchanged.
        let data = try JSONEncoder().encode(Self.repeater)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["toneSqelchFrequency"] as? Double == 100.0)
        #expect(try JSONDecoder().decode(MemoryChannel.self, from: data) == Self.repeater)
    }
}
