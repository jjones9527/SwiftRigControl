import Foundation

// `\set_clock` / `\get_clock` (rigctl_parse.c:773-908, 6437-6524). The set
// argument is `local`, `utc`, `YYYY-MM-DDTHH:MM:SS[.sss]±ZZ[:ZZ]` or
// `YYYY-MM-DDTHH:MM±ZZ`; the offset is `±HH`, `±HHMM` or `±HH:MM`. The get
// reply is `YYYY-MM-DDTHH:MM:SS.sss±HH:MM`.

extension RigctldCommandHandler {

    /// Parses Hamlib's clock offset token to a signed ±HHMM integer.
    static func parseClockOffset(_ token: Substring) -> Int? {
        let c = Array(token)
        guard let sign = c.first, sign == "+" || sign == "-", [3, 5, 6].contains(c.count),
              c[1].isASCII, c[1].isNumber, c[2].isASCII, c[2].isNumber else { return nil }
        let hours = Int(String(c[1...2]))!
        var minutes = 0
        if c.count == 5 {
            guard c[3...4].allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            minutes = Int(String(c[3...4]))!
        } else if c.count == 6 {
            guard c[3] == ":", c[4...5].allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            minutes = Int(String(c[4...5]))!
        }
        guard hours <= 23, minutes <= 59 else { return nil }
        return (sign == "-" ? -1 : 1) * (hours * 100 + minutes)
    }

    /// Parses `parse_protocol_clock`'s timestamp forms. Fractions are accepted
    /// and dropped (radios have no sub-second field).
    static func parseClockTimestamp(_ stamp: String) -> RigClock? {
        let c = Array(stamp)
        guard c.count >= 19, c[4] == "-", c[7] == "-", c[10] == "T", c[13] == ":" else { return nil }
        func number(_ range: Range<Int>) -> Int? {
            let part = c[range]
            return part.allSatisfy({ $0.isASCII && $0.isNumber }) ? Int(String(part)) : nil
        }
        guard let year = number(0..<4), let month = number(5..<7), let day = number(8..<10),
              let hour = number(11..<13), let minute = number(14..<16) else { return nil }
        var second = 0
        let offsetStart: Int
        if c[16] == "+" || c[16] == "-" {
            offsetStart = 16
        } else {
            guard c[16] == ":", let s = number(17..<19) else { return nil }
            second = s
            guard c.count > 19 else { return nil }
            if c[19] == "+" || c[19] == "-" {
                offsetStart = 19
            } else {
                guard c[19] == "." else { return nil }
                guard let start = c[19...].firstIndex(where: { $0 == "+" || $0 == "-" }), start > 20,
                      c[20..<start].allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
                offsetStart = start
            }
        }
        guard let offset = parseClockOffset(Substring(String(c[offsetStart...]))) else { return nil }
        return RigClock(year: year, month: month, day: day, hour: hour, minute: minute, second: second, utcOffset: offset)
    }

    func setClock(_ stamp: String, command: RigctldCommand) async throws -> RigctldResponse {
        var text = stamp
        switch stamp.lowercased() {
        case "local", "utc":
            let utc = stamp.lowercased() == "utc"
            let zone = utc ? TimeZone(identifier: "UTC")! : TimeZone.current
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let f = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date())
            let offset = zone.secondsFromGMT() / 60
            text = String(format: "%04d-%02d-%02dT%02d:%02d:%02d%@%02d:%02d", f.year!, f.month!, f.day!, f.hour!, f.minute!, f.second!,
                          offset < 0 ? "-" : "+", abs(offset) / 60, abs(offset) % 60)
        default: break
        }
        guard let clock = Self.parseClockTimestamp(text) else { return .error(.invalidParam, command: command) }
        try await rigController.setRadioClock(clock)
        return .ok(command: command)
    }

    func getClock(command: RigctldCommand) async throws -> RigctldResponse {
        let c = try await rigController.radioClock()
        let offset = abs(c.utcOffset)
        let line = String(format: "%04d-%02d-%02dT%02d:%02d:%06.3f%@%02d:%02d", c.year, c.month, c.day, c.hour, c.minute,
                          Double(c.second), c.utcOffset >= 0 ? "+" : "-", offset / 100, offset % 100)
        return RigctldResponse(value: line, command: command)
    }
}
