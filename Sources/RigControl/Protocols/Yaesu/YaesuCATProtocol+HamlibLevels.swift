import Foundation

// MARK: - Hamlib-unit levels (newcat_set_level / newcat_get_level)
//
// Ported from Hamlib 49d0aeb newcat.c per model:
// - VOXDELAY `VD`: tenths -> ms. FT-950/450/FTDX-1200 clamp 30-3000 ms;
//   FTDX-101D/MP, FTDX-10, FT-710 use a menu index; others clamp 0-5000 ms.
//   Hamlib's ms getter divides by 10 (hundredths), inconsistent with its own
//   setter and rig.h's tenths; we divide by 100.
// - ANTIVOX: antivox_cmd_table (AV, EX176, EX183, EX145/EX147, EX1619,
//   EX117, EX042), value in 0.01 steps (level_gran_yaesu.h).
// - NOTCHF `BP01nnn` (FTDX-9000 `BPnnn`) in 10 Hz units with per-model limits.
// - METER `MS`: FTDX-101 `MS0n`, FTDX-10 `MSn0`, others `MSn`. Hamlib reads
//   the first digit after MS, which on the FTDX-101 is the fixed 0; we read
//   the digit the setter writes.
// - IF `IS`: per-model format, clamped to the model's max_ifshift.
// - BKINDL `SD`: tenths of dots -> ms at the current key speed (`KS`), index
//   table on FTDX-101/10/FT-710, ms elsewhere with per-model limits.
// - BAND_SELECT `BS` (set only), band2rig mapping.
// FTX-1 uses its separate backend's command formats below. Not ported:
// FTDX-9000 IF (no max_ifshift), FTDX-101 USB_AF (different read/write menus).

extension YaesuCATProtocol: SupportsHamlibLevels {

    private var model: YaesuReceiverSettingsModel? { receiverSettingsModel }

    public func readableHamlibLevels(model: String) -> Set<HamlibLevel> { readableHamlibLevels }

    public func writableHamlibLevels(model: String) -> Set<HamlibLevel> { hamlibLevelBase }

    private var readableHamlibLevels: Set<HamlibLevel> {
        var levels = hamlibLevelBase
        if model != .ftx1 { levels.remove(.bandSelect) } // FTX-1 derives it from frequency
        return levels
    }


    private var hamlibLevelBase: Set<HamlibLevel> {
        guard let model else { return [] }
        if model == .ftx1 { return [.audioPeakFilter, .notchFrequency, .voxDelay, .antiVOX, .ifShift, .breakInDelay, .breakInDelayMilliseconds, .meter, .bandSelect] }
        var levels: Set<HamlibLevel> = [.voxDelay, .notchFrequency, .meter, .breakInDelay, .bandSelect]
        if model == .ft991 || model == .ft991a { levels.insert(.breakInDelayMilliseconds) }
        if antiVOXCommands(model) != nil { levels.insert(.antiVOX) }
        if maxIFShift(model) > 0 { levels.insert(.ifShift) }
        return levels
    }

    public func setHamlibLevel(_ level: HamlibLevel, value: Double, model _: String) async throws {
        try await withCATTransaction {
            guard let model, hamlibLevelBase.contains(level) else {
                throw RigError.unsupportedOperation("\(level.rawValue) is not mapped for this Yaesu model")
            }
            guard value.isFinite, (-1_000_000_000...1_000_000_000).contains(value) else {
                throw RigError.invalidParameter("Level must be finite and representable")
            }
            let integer = Int(value.rounded())
            // newcat_set_level -> check_level_param (misc.c:1128): Hamlib
            // rejects values outside the model's level_gran range before I/O.
            if let range = Self.levelRange(level, model: model), !range.contains(value) {
                throw RigError.invalidParameter("\(level.rawValue) must be \(range.lowerBound) ... \(range.upperBound)")
            }
            if model == .ftx1 {
                switch level {
                case .audioPeakFilter:
                    guard (0...1).contains(value) else { throw RigError.invalidParameter("APF must be 0...1") }
                    try await sendSetCommand(String(format: "CO03%04d", Int(value * 50)))
                case .breakInDelay:
                    let wpm = try await keySpeedForBreakIn()
                    let millis = Int((1200.0 / Double(wpm) * Double(integer) / 10).rounded(.up))
                    let code = Self.nearestFTX1Delay(millis)
                    try await sendSetCommand(String(format: "SD%02d", code))
                case .breakInDelayMilliseconds:
                    guard value.rounded() == value, (30...3000).contains(value) else { throw RigError.invalidParameter("BKIN_DLYMS must be 30...3000 ms") }
                    try await sendSetCommand(String(format: "SD%02d", Self.nearestFTX1Delay(integer)))
                case .meter:
                    guard let code = Self.ftx1MeterCodes[integer] else { throw RigError.invalidParameter("Unsupported METER") }
                    try await sendCommand("MS")
                    let reply = Array(try await receiveResponse())
                    guard reply.count == 4, String(reply.prefix(2)) == "MS", let sub = reply.last?.wholeNumberValue, sub <= 5,
                          let main = reply[2].wholeNumberValue, main <= 5 else { throw RigError.invalidResponse }
                    try await sendSetCommand("MS\(code)\(sub)")
                case .bandSelect:
                    guard let code = Self.ftx1BandCodes[integer] else { throw RigError.invalidParameter("Unsupported BAND_SELECT") }
                    try await sendSetCommand(String(format: "BS0%02d", code))
                case .ifShift:
                    let sign = integer < 0 ? "-" : "+"
                    try await sendSetCommand(String(format: "IS0%d%@%04d", integer == 0 ? 0 : 1, sign, abs(integer)))
                case .voxDelay:
                    let milliseconds = integer * 100
                    let index = Self.ftx1VOXDelays.indices.min {
                        abs(Self.ftx1VOXDelays[$0] - milliseconds) < abs(Self.ftx1VOXDelays[$1] - milliseconds)
                    } ?? 0
                    try await sendSetCommand(String(format: "VD%02d", index))
                case .antiVOX:
                    guard (0...1).contains(value) else { throw RigError.invalidParameter("ANTIVOX must be 0...1") }
                    try await sendSetCommand(String(format: "AO%03d", Int(value * 100)))
                case .notchFrequency:
                    let raw = min(320, max(1, integer / 10))
                    try await sendSetCommand(String(format: "BP01%03d", raw))
                default: throw RigError.unsupportedOperation("Unsupported FTX-1 level")
                }
                return
            }
            switch level {
            case .voxDelay:
                try await sendSetCommand(voxDelaySetCommand(model, tenths: integer))
            case .antiVOX:
                let step = Int(value / 0.01 + 0.5)
                try await sendSetCommand(antiVOXCommands(model)!.set + String(format: "%03d", step))
            case .notchFrequency:
                try await sendSetCommand(notchSetCommand(model, hz: integer))
            case .meter:
                try await sendSetCommand(try meterSetCommand(model, meter: integer))
            case .ifShift:
                try await sendSetCommand(ifShiftSetCommand(model, hz: integer))
            case .breakInDelay:
                let wpm = try await keySpeedForBreakIn()
                let millis = Int((Double(1200) / Double(wpm) * Double(integer) / 10).rounded(.up))
                try await sendSetCommand(breakInSetCommand(model, millis: millis))
            case .breakInDelayMilliseconds:
                guard value.rounded() == value, (30...3000).contains(value) else { throw RigError.invalidParameter("BKIN_DLYMS must be 30...3000 ms") }
                try await sendSetCommand(breakInSetCommand(model, millis: integer))
            case .bandSelect:
                guard let band = Self.band2rig[integer] else {
                    throw RigError.invalidParameter("Unsupported BAND_SELECT \(integer)")
                }
                try await sendSetCommand(String(format: "BS%02d", band))
            default:
                throw RigError.unsupportedOperation("\(level.rawValue) is not mapped for this Yaesu model")
            }
        }
    }

    public func hamlibLevel(_ level: HamlibLevel, model _: String) async throws -> Double {
        try await withCATTransaction {
            guard let model, readableHamlibLevels.contains(level) else {
                throw RigError.unsupportedOperation("\(level.rawValue) is not readable on this Yaesu model")
            }
            if model == .ftx1 {
                switch level {
                case .audioPeakFilter:
                    let raw = try await readNumber("CO03")
                    guard (0...50).contains(raw) else { throw RigError.invalidResponse }
                    return Double(raw) / 50
                case .breakInDelay:
                    let raw = try await readNumber("SD")
                    guard Self.ftx1VOXDelays.indices.contains(raw) else { throw RigError.invalidResponse }
                    let wpm = try await keySpeedForBreakIn()
                    return (Double(Self.ftx1VOXDelays[raw]) / (1200 / Double(wpm)) * 10).rounded(.up)
                case .breakInDelayMilliseconds:
                    let raw = try await readNumber("SD")
                    guard Self.ftx1VOXDelays.indices.contains(raw) else { throw RigError.invalidResponse }
                    return Double(Self.ftx1VOXDelays[raw])
                case .meter:
                    try await sendCommand("MS")
                    let reply = Array(try await receiveResponse())
                    guard reply.count == 4, String(reply.prefix(2)) == "MS", let code = reply[2].wholeNumberValue,
                          let sub = reply[3].wholeNumberValue, sub <= 5,
                          let meter = Self.ftx1MeterCodes.first(where: { $0.value == code })?.key else { throw RigError.invalidResponse }
                    return Double(meter)
                case .bandSelect:
                    return Double(Self.ftx1Band(for: try await getFrequencyInTransaction(vfo: .a)))
                case .ifShift:
                    try await sendCommand("IS0")
                    let reply = Array(try await receiveResponse())
                    guard reply.count == 9, String(reply[0..<3]) == "IS0",
                          reply[3] == "0" || reply[3] == "1",
                          reply[4] == "+" || reply[4] == "-",
                          reply[5..<9].allSatisfy({ $0.isASCII && $0.isNumber }),
                          let magnitude = Int(String(reply[5..<9])), magnitude <= 1200 else {
                        throw RigError.invalidResponse
                    }
                    return Double(reply[4] == "-" ? -magnitude : magnitude)
                case .voxDelay:
                    let raw = try await readNumber("VD")
                    guard Self.ftx1VOXDelays.indices.contains(raw) else { throw RigError.invalidResponse }
                    return Double(Self.ftx1VOXDelays[raw] / 100)
                case .antiVOX:
                    let raw = try await readNumber("AO")
                    guard (0...100).contains(raw) else { throw RigError.invalidResponse }
                    return Double(raw) / 100
                case .notchFrequency:
                    let raw = try await readNumber("BP01")
                    guard (1...320).contains(raw) else { throw RigError.invalidResponse }
                    return Double(raw * 10)
                default: throw RigError.unsupportedOperation("Unsupported FTX-1 level")
                }
            }
            switch level {
            case .voxDelay:
                let raw = try await readNumber("VD")
                if Self.usesIndexedDelays(model) {
                    // newcat_get_level: 0,1 -> 0; 2,3 -> 1; 4,5 -> 2; n -> n - 3.
                    switch raw {
                    case 0, 1: return 0
                    case 2, 3: return 1
                    case 4, 5: return 2
                    default: return Double(raw - 3)
                    }
                }
                return Double(raw / 100)
            case .antiVOX:
                let query = antiVOXCommands(model)!.get
                return Double(try await readNumber(query)) * 0.01
            case .notchFrequency:
                return Double(try await readNumber(model == .ftdx9000 ? "BP" : "BP01") * 10)
            case .meter:
                return Double(try await readMeter(model))
            case .ifShift:
                try await sendCommand("IS0")
                let reply = try await receiveResponse()
                // IS0+0100 or IS00+0100: the signed 4-digit tail.
                guard reply.hasPrefix("IS"), reply.count >= 7,
                      let hz = Int(reply.suffix(5)) else { throw RigError.invalidResponse }
                return Double(hz)
            case .breakInDelay:
                let raw = try await readNumber("SD")
                let millis: Int
                if Self.usesIndexedDelays(model) {
                    let table = [30, 50, 100, 150, 200, 250, 300]
                    millis = raw < table.count ? table[raw] : (raw - 6) * 100 + 300
                } else {
                    millis = raw
                }
                let wpm = try await keySpeedForBreakIn()
                return (Double(millis) / (1200 / Double(wpm)) * 10).rounded(.up)
            case .breakInDelayMilliseconds:
                let millis = try await readNumber("SD")
                guard (30...3000).contains(millis) else { throw RigError.invalidResponse }
                return Double(millis)
            default:
                throw RigError.unsupportedOperation("\(level.rawValue) is not readable on this Yaesu model")
            }
        }
    }

    // MARK: Per-model encodings

    /// level_gran_yaesu.h ranges with per-model NOTCHF overrides
    /// (ft1200.c, ft2000.c, ft450.c, ft5000.c, ft3000.c: 4000 Hz; ft9000.c,
    /// ft950.c: 3000 Hz). METER and BAND_SELECT carry no range.
    static func levelRange(_ level: HamlibLevel, model: YaesuReceiverSettingsModel) -> ClosedRange<Double>? {
        switch level {
        case .voxDelay: return model == .ftx1 ? 0...300 : 3...300
        case .breakInDelay: return 30...3000
        case .ifShift: return -1200...1200
        case .antiVOX: return 0...1
        case .notchFrequency:
            switch model {
            case .ftdx1200, .ft2000, .ft450, .ft450d, .ftdx5000, .ftdx3000: return 1...4000
            case .ftdx9000, .ft950: return 1...3000
            default: return 1...3200
            }
        default: return nil
        }
    }

    private static let ftx1MeterCodes = [32: 0, 2: 1, 4: 2, 64: 3, 8: 4, 1: 5]
    private static let ftx1BandCodes = Dictionary(uniqueKeysWithValues: (0...11).map { ($0, $0) } + [(14, 12), (15, 13), (16, 14)])

    private static func nearestFTX1Delay(_ millis: Int) -> Int {
        ftx1VOXDelays.indices.min { abs(ftx1VOXDelays[$0] - millis) < abs(ftx1VOXDelays[$1] - millis) } ?? 0
    }

    private static func ftx1Band(for hz: UInt64) -> Int {
        let ranges: [(Range<UInt64>, Int)] = [
            (1_800_000..<2_000_000, 0), (3_500_000..<4_000_000, 1), (5_000_000..<5_500_000, 2),
            (7_000_000..<7_300_000, 3), (10_100_000..<10_150_000, 4), (14_000_000..<14_350_000, 5),
            (18_068_000..<18_168_000, 6), (21_000_000..<21_450_000, 7), (24_890_000..<24_990_000, 8),
            (28_000_000..<29_700_000, 9), (50_000_000..<54_000_000, 10),
            (118_000_000..<137_000_000, 14), (144_000_000..<148_000_000, 15), (430_000_000..<450_000_000, 16)
        ]
        return ranges.first(where: { $0.0.contains(hz) })?.1 ?? 11
    }

    private static let ftx1VOXDelays = [30, 50, 100, 150, 200, 250] + Array(stride(from: 300, through: 3000, by: 100))

    private static func usesIndexedDelays(_ model: YaesuReceiverSettingsModel) -> Bool {
        [.ftdx101d, .ftdx101mp, .ftdx10, .ft710].contains(model)
    }

    private func voxDelaySetCommand(_ model: YaesuReceiverSettingsModel, tenths: Int) -> String {
        var millis = tenths * 100
        if [.ft950, .ft450, .ft450d, .ftdx1200, .ft991, .ft991a].contains(model) {
            if millis < 100 { millis = 30 }
            return String(format: "VD%04d", min(millis, 3000))
        }
        if Self.usesIndexedDelays(model) {
            let index: Int
            if millis == 0 { index = 0 }
            else if millis <= 100 { index = 2 }
            else if millis <= 200 { index = 4 }
            else if millis > 3000 { index = 33 }
            else { index = (millis - 300) / 100 + 6 }
            return String(format: "VD%02d", index)
        }
        return String(format: "VD%04d", min(max(millis, 0), 5000))
    }

    private func antiVOXCommands(_ model: YaesuReceiverSettingsModel) -> (set: String, get: String)? {
        switch model {
        case .ftdx101d, .ftdx101mp, .ftdx10, .ft710: return ("AV", "AV")
        case .ftdx5000: return ("EX176", "EX176")
        case .ftdx3000, .ftdx1200: return ("EX183", "EX183")
        case .ft991, .ft991a: return ("EX145", "EX147")
        case .ft891: return ("EX1619", "EX1619")
        case .ft950: return ("EX117", "EX117")
        case .ft2000: return ("EX042", "EX042")
        default: return nil
        }
    }

    private func notchSetCommand(_ model: YaesuReceiverSettingsModel, hz: Int) -> String {
        var units = hz / 10
        units = max(units, model == .ftdx9000 ? 0 : 1)
        if [.ft891, .ft991, .ft991a, .ftdx101d, .ftdx101mp, .ftdx10].contains(model) { units = min(units, 320) }
        units = min(units, [.ft950, .ftdx9000].contains(model) ? 300 : 400)
        return model == .ftdx9000 ? String(format: "BP%03d", units) : String(format: "BP01%03d", units)
    }

    /// Hamlib meter_level_e (rig.h) -> newcat MS digit.
    private static let meterDigits: [Int: Int] = [2: 0, 4: 1, 32: 2, 1: 3, 8: 4, 64: 5]

    private func meterSetCommand(_ model: YaesuReceiverSettingsModel, meter: Int) throws -> String {
        guard let digit = Self.meterDigits[meter] else {
            throw RigError.invalidParameter("Unsupported METER \(meter)")
        }
        // Hamlib returns success without sending PO on the FT-950, which
        // has no PO meter; report it instead of a silent no-op.
        if model == .ft950, meter == 32 {
            throw RigError.unsupportedOperation("The FT-950 has no PO meter selection")
        }
        switch model {
        case .ftdx101d, .ftdx101mp: return "MS0\(digit)"
        case .ftdx10: return "MS\(digit)0"
        default: return "MS\(digit)"
        }
    }

    private func readMeter(_ model: YaesuReceiverSettingsModel) async throws -> Int {
        try await sendCommand("MS")
        let reply = try await receiveResponse()
        let digits = Array(reply.dropFirst(2))
        guard reply.hasPrefix("MS"), !digits.isEmpty else { throw RigError.invalidResponse }
        let digit = (model == .ftdx101d || model == .ftdx101mp) ? digits.last : digits.first
        guard let value = digit?.wholeNumberValue,
              let meter = Self.meterDigits.first(where: { $0.value == value })?.key else {
            throw RigError.invalidResponse
        }
        return meter
    }

    private func maxIFShift(_ model: YaesuReceiverSettingsModel) -> Int {
        switch model {
        case .ftdx101d, .ftdx101mp, .ft991, .ft991a, .ft710, .ftdx10, .ft891, .ftdx1200: return 1200
        case .ft450, .ft450d, .ft2000, .ft950, .ftdx3000, .ftdx5000: return 1000
        default: return 0
        }
    }

    private func ifShiftSetCommand(_ model: YaesuReceiverSettingsModel, hz: Int) -> String {
        let limit = maxIFShift(model)
        let value = min(max(hz, -limit), limit)
        let signed = String(format: "%+05d", value)
        switch model {
        case .ftdx101d, .ftdx101mp, .ftdx10, .ft710: return "IS00" + signed
        case .ft891: return "IS0\(value == 0 ? 0 : 1)" + signed
        default: return "IS0" + signed
        }
    }

    private func breakInSetCommand(_ model: YaesuReceiverSettingsModel, millis: Int) -> String {
        if Self.usesIndexedDelays(model) {
            let index: Int
            switch millis {
            case ...30: index = 0
            case ...50: index = 1
            case ...100: index = 2
            case ...150: index = 3
            case ...200: index = 4
            case ...250: index = 5
            case 2901...: index = 33
            default: index = 6 + (millis - 300) / 100
            }
            return String(format: "SD%02d", index)
        }
        let limits: ClosedRange<Int>
        switch model {
        case .ftdx5000: limits = 20...5000
        case .ft950, .ft450, .ft450d, .ft891, .ft991, .ft991a, .ftdx1200, .ftdx3000: limits = 30...3000
        case .ft2000, .ftdx9000: limits = 0...5000
        default: limits = 1...5000
        }
        return String(format: "SD%04d", min(max(millis, limits.lowerBound), limits.upperBound))
    }

    /// Hamlib hamlib_band_t -> newcat BS band (band2rig, newcat.c:4094-4135).
    static let band2rig: [Int: Int] = [
        0: 0, 1: 1, 2: 2, 3: 3, 4: 4, 5: 5, 6: 6, 7: 7, 8: 8, 9: 9, 10: 10, 11: 11, 12: 12,
        14: 14, 15: 15, 16: 16,
    ]

    private func keySpeedForBreakIn() async throws -> Int {
        let wpm = try await readNumber("KS")
        guard wpm > 0 else { throw RigError.invalidResponse }
        return wpm
    }

    /// Sends `query` and parses the unsigned digits after it.
    private func readNumber(_ query: String) async throws -> Int {
        try await sendCommand(query)
        let reply = try await receiveResponse()
        let tail = reply.dropFirst(query.count)
        guard reply.hasPrefix(query), !tail.isEmpty, tail.allSatisfy({ $0.isASCII && $0.isNumber }),
              let value = Int(tail) else {
            throw RigError.invalidResponse
        }
        return value
    }
}
