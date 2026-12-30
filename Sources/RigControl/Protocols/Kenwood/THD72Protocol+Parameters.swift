import Foundation

// MARK: - Hamlib radio parameters (thd72_set_parm / thd74_get_parm)
//
// TH-D72 / TH-D72A (thd72.c:1162-1230, THD72_PARMS = APO | TIME):
//   APO  menu item 3 of `MU`: set 0 -> 0, <= 15 -> 1, <= 30 -> 2, else 3;
//        read through thd72apo[] = 0, 15, 30, 60 minutes. The whole `MU`
//        string is read, one digit changed and written back (the same
//        read-modify-write as the other menu items here).
//   TIME Hamlib's setter returns -RIG_EINVAL, so TIME is read-only. Its
//        getter parses `RT` at offset 11 as hhmmss (thd72.c:1206-1216). Bench
//        2026-12-30: the TH-D72A answers `RT yyyymmddhhmmss` (a 4-digit year,
//        `RT 20261230101035`), so offset 11 is the hour and rigctl 4.7.2 read
//        36629 at 10:10:29. We require that 14-digit layout and reject
//        anything else, where Hamlib would scan whatever is there.
// TH-D74 (thd74.c:1690-1725, THD74_PARMS = TIME): read-only, for the same
//   setter reason. Hamlib's TIME getter parses at offset 11 of `RT`, which
//   reads minutes and seconds if the reply is the 12-digit `RT yymmddhhmmss`
//   that the same file's thd75_parse_clock (thd74.c:1781-1805) accepts. We
//   decode that validated layout instead and reject anything else.
// The TH-D75 declares no parameters (thd74.c:2882).

extension THD72Protocol: SupportsHamlibParameters {

    private static let apoMinutes = [0, 15, 30, 60]

    /// The Hamlib parameters this model can read and write.
    ///
    /// - Parameter model: The radio's full catalog name.
    public func supportedParameters(model: String) async -> (readable: Set<HamlibParameter>, writable: Set<HamlibParameter>) {
        switch model {
        case "Kenwood TH-D72", "Kenwood TH-D72A": return family == .thd72 ? ([.autoPowerOff, .time], [.autoPowerOff]) : ([], [])
        case "Kenwood TH-D74": return family == .thd74 ? ([.time], []) : ([], [])
        default: return ([], [])
        }
    }

    /// Writes a radio parameter (Hamlib `set_parm`).
    ///
    /// - Parameters:
    ///   - parameter: The parameter to change.
    ///   - value: The value in Hamlib's unit for that parameter.
    /// - Throws: ``RigError`` if unsupported, out of range or rejected.
    public func setParameter(_ parameter: HamlibParameter, value: Double) async throws {
        guard parameter == .autoPowerOff, family == .thd72 else {
            throw RigError.unsupportedOperation("\(parameter.rawValue) is not settable on this radio")
        }
        let minutes = Int(value)
        let item = minutes == 0 ? 0 : minutes <= 15 ? 1 : minutes <= 30 ? 2 : 3
        try await withCATTransaction {
            var fields = try await readLevelMenu()
            fields[3] = String(item)
            let command = "MU " + fields.joined(separator: ",")
            try await sendCommand(command)
            guard try await receiveResponse() == command else { throw RigError.commandFailed("MU rejected") }
        }
    }

    /// Reads a radio parameter (Hamlib `get_parm`).
    ///
    /// - Parameter parameter: The parameter to read.
    /// - Returns: The value in Hamlib's unit for that parameter.
    /// - Throws: ``RigError`` if unsupported or the reply is invalid.
    public func parameter(_ parameter: HamlibParameter) async throws -> Double {
        switch (parameter, family) {
        case (.autoPowerOff, .thd72):
            return try await withCATTransaction {
                let fields = try await readLevelMenu()
                guard let index = Int(fields[3], radix: 16), index < Self.apoMinutes.count else {
                    throw RigError.invalidResponse
                }
                return Double(Self.apoMinutes[index])
            }
        case (.time, .thd72):
            return try await withCATTransaction {
                try await sendCommand("RT")
                let digits = Array(try await receiveResponse())
                guard digits.count == 17, String(digits[0..<3]) == "RT ",
                      digits[3...].allSatisfy({ $0.isASCII && $0.isNumber }) else { throw RigError.invalidResponse }
                let pair = { (i: Int) in Int(String(digits[i..<i + 2]))! }
                let (hour, minute, second) = (pair(11), pair(13), pair(15))
                guard pair(7) >= 1, pair(7) <= 12, pair(9) >= 1, pair(9) <= 31, hour < 24, minute < 60, second < 60 else {
                    throw RigError.invalidResponse
                }
                return Double(hour * 3600 + minute * 60 + second)
            }
        case (.time, .thd74):
            return try await withCATTransaction {
                try await sendCommand("RT")
                let digits = Array(try await receiveResponse())
                guard digits.count == 15, String(digits[0..<3]) == "RT ",
                      digits[3...].allSatisfy({ $0.isASCII && $0.isNumber }) else { throw RigError.invalidResponse }
                let pair = { (i: Int) in Int(String(digits[i..<i + 2]))! }
                let (hour, minute, second) = (pair(9), pair(11), pair(13))
                guard pair(5) >= 1, pair(5) <= 12, pair(7) >= 1, pair(7) <= 31, hour < 24, minute < 60, second < 60 else {
                    throw RigError.invalidResponse
                }
                return Double(hour * 3600 + minute * 60 + second)
            }
        default:
            throw RigError.unsupportedOperation("\(parameter.rawValue) is not readable on this radio")
        }
    }
}

// MARK: - TH-D75 clock (thd75_set_clock / thd75_get_clock, thd74.c:1807-1900)
//
// `RT yymmddhhmmss` both ways. The set reply must repeat the command and
// parse as a valid clock; the radio has no UTC offset, so only 0 is accepted
// (Hamlib answers -RIG_ENAVAIL for others). Only the TH-D75 declares the
// clock in Hamlib.

extension THD72Protocol: SupportsClock {

    /// Whether this model's clock can be set and read.
    ///
    /// - Parameter model: The radio's full catalog name.
    public func supportsClock(model: String) async -> Bool {
        model == "Kenwood TH-D75" && family == .thd74
    }

    /// Sets the radio's clock (Hamlib `set_clock`).
    ///
    /// - Parameter clock: Date, time and UTC offset to write.
    /// - Throws: ``RigError`` if unsupported, out of range or rejected.
    public func setClock(_ clock: RigClock) async throws {
        guard clock.utcOffset == 0 else {
            throw RigError.unsupportedOperation("TH-D75 clock has no UTC offset")
        }
        let command = String(format: "RT %02d%02d%02d%02d%02d%02d", clock.year % 100, clock.month, clock.day,
                             clock.hour, clock.minute, clock.second)
        try await withCATTransaction {
            try await sendCommand(command)
            let reply = try await receiveResponse()
            _ = try Self.parseClock(reply)
            guard reply == command else { throw RigError.invalidResponse }
        }
    }

    /// Reads the radio's clock (Hamlib `get_clock`).
    ///
    /// - Returns: The date, time and UTC offset the radio reports.
    /// - Throws: ``RigError`` if unsupported or the reply is invalid.
    public func readClock() async throws -> RigClock {
        try await withCATTransaction {
            try await sendCommand("RT")
            return try Self.parseClock(try await receiveResponse())
        }
    }

    static func parseClock(_ reply: String) throws -> RigClock {
        let chars = Array(reply)
        guard chars.count == 15, String(chars[0..<3]) == "RT ", chars[3...].allSatisfy({ $0.isASCII && $0.isNumber }) else {
            throw RigError.invalidResponse
        }
        let pair = { (i: Int) in Int(String(chars[i..<i + 2]))! }
        let clock = RigClock(year: 2000 + pair(3), month: pair(5), day: pair(7), hour: pair(9), minute: pair(11), second: pair(13))
        do { try clock.validate() } catch { throw RigError.invalidResponse }
        return clock
    }
}
