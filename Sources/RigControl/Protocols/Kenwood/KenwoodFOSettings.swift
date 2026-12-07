import Foundation

// Hamlib 49d0aeb: thd72.c:524-844, thd74.c:665-1005,
// thd7x.c:242-381 and tmd710.c:1315-1542,1684-1902.
// Keep the original strings so every unrelated packed field survives a write.
enum KenwoodFOLayout: Sendable {
    case thd72, thd74, tm

    var settings: Set<ReceiverSetting> {
        [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch,
         self == .tm ? .dcsSquelch : .dcsCode]
    }

    var steps: [Int] {
        switch self {
        // Index 2 is unused. Hamlib's D72 getter only accepts indices 0...9.
        case .thd72: [5000, 6250, 0, 10000, 12500, 15000, 20000, 25000, 30000, 50000]
        case .thd74: [5000, 6250, 8330, 9000, 10000, 12500, 15000, 20000, 25000, 30000, 50000, 100000]
        case .tm: [5000, 6250, 8330, 10000, 12500, 15000, 20000, 25000, 30000, 50000, 100000]
        }
    }

    static let fineSteps = [20, 100, 500, 1000]
    static let tones = [670,693,719,744,770,797,825,854,885,915,948,974,1000,1035,
        1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1622,1679,
        1738,1799,1862,1928,2035,2065,2107,2181,2257,2291,2336,2418,2503,2541]
    static let codes = [23,25,26,31,32,36,43,47,51,53,54,65,71,72,73,74,114,115,
        116,122,125,131,132,134,143,145,152,155,156,162,165,172,174,205,212,223,
        225,226,243,244,245,246,251,252,255,261,263,265,266,271,274,306,311,315,
        325,331,332,343,346,351,356,364,365,371,411,412,413,423,431,432,445,446,
        452,454,455,462,464,465,466,503,506,516,523,526,532,546,565,606,612,624,
        627,631,632,654,662,664,703,712,723,731,732,734,743,754]

    func validate(_ setting: ReceiverSetting, value: Int) throws {
        guard settings.contains(setting) else { throw RigError.unsupportedOperation(setting.rawValue) }
        let valid: Bool
        switch setting {
        case .tuningStep: valid = value > 0 && (steps.contains(value) || self == .thd74 && Self.fineSteps.contains(value))
        case .repeaterShift: valid = (-1...1).contains(value)
        case .repeaterOffset: valid = value >= 0 && value <= (self == .thd74 ? 9_999_999_999 : 99_999_999)
        case .ctcssTone, .ctcssSquelch: valid = Self.tones.contains(value) || self != .tm && value == 0
        case .dcsCode, .dcsSquelch: valid = value == 0 || Self.codes.contains(value)
        }
        guard valid else { throw RigError.invalidParameter("Unsupported \(setting.rawValue) value") }
    }

    /// FO field holding a function's on/off flag: tmd710_fo tone/ct
    /// (tmd710.c), thd72 items 22/24 (thd72_set_func), thd7x
    /// tone_enabled/ctcss_enabled (thd74_set_func).
    func flagIndex(for function: RigFunction) -> Int? {
        switch function {
        case .ctcssTone: return self == .thd74 ? 8 : 5
        case .ctcssSquelch: return self == .thd74 ? 9 : 6
        case .reverseSplit: return self == .tm ? 4 : nil
        default: return nil
        }
    }

    func parse(_ response: String, vfo: VFO) throws -> [String] {
        let band = vfo == .b || vfo == .sub ? "1" : "0"
        guard response.hasPrefix("FO \(band),"), response.utf8.allSatisfy({ $0 >= 32 && $0 <= 126 }) else {
            throw RigError.invalidResponse
        }
        let fields = response.dropFirst(3).split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == (self == .thd74 ? 21 : 13) else { throw RigError.invalidResponse }
        for (index, field) in fields.enumerated() {
            if self == .thd74 && index == 18 {
                guard field.utf8.count <= 8 else { throw RigError.invalidResponse }
                continue
            }
            if self == .thd74 && (index == 3 || index == 4) {
                guard field.count == 1, let step = Int(field, radix: 16), step <= 11 else { throw RigError.invalidResponse }
                continue
            }
            guard !field.isEmpty, field.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }), Int(field) != nil else {
                throw RigError.invalidResponse
            }
        }
        guard fields[1].count == 10 else { throw RigError.invalidResponse }
        if self == .thd74 {
            guard fields[2].count == 10 else { throw RigError.invalidResponse }
            let limits = [5:9,6:1,7:3,8:1,9:1,10:1,11:1,12:1,13:3,14:41,15:41,16:103,17:3,19:2,20:99]
            for (index, max) in limits {
                guard let value = Int(fields[index]), value <= max else { throw RigError.invalidResponse }
            }
        } else {
            guard fields[11].count == 8, let step = Int(fields[2]), steps.indices.contains(step), steps[step] > 0,
                  let shift = Int(fields[3]), shift <= 3 else { throw RigError.invalidResponse }
            for index in 4...7 { guard fields[index] == "0" || fields[index] == "1" else { throw RigError.invalidResponse } }
            guard let tone = Int(fields[8]), tone < Self.tones.count,
                  let sql = Int(fields[9]), sql < Self.tones.count,
                  let code = Int(fields[10]), code < Self.codes.count,
                  let mode = Int(fields[12]), mode <= 2 else { throw RigError.invalidResponse }
        }
        return fields
    }

    func value(_ setting: ReceiverSetting, fields: [String]) throws -> Int {
        switch setting {
        case .tuningStep:
            if self == .thd74 {
                return fields[6] == "1" ? Self.fineSteps[Int(fields[7])!] : steps[Int(fields[3], radix: 16)!]
            }
            return steps[Int(fields[2])!]
        case .repeaterShift:
            let code = Int(fields[self == .thd74 ? 13 : 3])!
            return code == 1 ? 1 : code == 2 ? -1 : 0
        case .repeaterOffset: return Int(fields[self == .thd74 ? 2 : 11])!
        case .ctcssTone, .ctcssSquelch:
            let tone = setting == .ctcssTone
            let index = self == .thd74 ? (tone ? 14 : 15) : (tone ? 8 : 9)
            let enabled = self == .thd74 ? (tone ? 8 : 9) : (tone ? 5 : 6)
            return self != .tm && fields[enabled] == "0" ? 0 : Self.tones[Int(fields[index])!]
        case .dcsCode, .dcsSquelch:
            let enabled = self == .thd74 ? 10 : 7
            return fields[enabled] == "0" ? 0 : Self.codes[Int(fields[self == .thd74 ? 16 : 10])!]
        }
    }

    func updating(_ setting: ReceiverSetting, value: Int, fields original: [String]) -> [String] {
        var fields = original
        switch setting {
        case .tuningStep:
            if self == .thd74 {
                if let fine = Self.fineSteps.firstIndex(of: value) {
                    fields[6] = "1"; fields[7] = String(fine)
                } else {
                    fields[6] = "0"; fields[3] = String(steps.firstIndex(of: value)!, radix: 16, uppercase: true)
                }
            } else { fields[2] = String(steps.firstIndex(of: value)!) }
        case .repeaterShift: fields[self == .thd74 ? 13 : 3] = value == 0 ? "0" : value > 0 ? "1" : "2"
        case .repeaterOffset: fields[self == .thd74 ? 2 : 11] = String(format: self == .thd74 ? "%010ld" : "%08ld", value)
        case .ctcssTone, .ctcssSquelch:
            let tone = setting == .ctcssTone
            let index = self == .thd74 ? (tone ? 14 : 15) : (tone ? 8 : 9)
            if self != .tm { fields[self == .thd74 ? (tone ? 8 : 9) : (tone ? 5 : 6)] = value == 0 ? "0" : "1" }
            if value != 0 || self == .thd72 { fields[index] = String(format: "%02ld", Self.tones.firstIndex(of: value) ?? 0) }
        case .dcsCode, .dcsSquelch:
            fields[self == .thd74 ? 10 : 7] = value == 0 ? "0" : "1"
            if value != 0 || self != .thd74 {
                fields[self == .thd74 ? 16 : 10] = String(format: "%03ld", Self.codes.firstIndex(of: value) ?? 0)
            }
        }
        return fields
    }
}
