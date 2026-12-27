import Foundation

// RFC 4180 reading and writing for the CHIRP CSV form of MemoryChannelSet
// (MemoryChannelSet+CSV.swift).

// MARK: - RFC 4180 text

/// Minimal RFC 4180 reader and writer.
enum CSVText {

    /// One record: its fields and the line it starts on.
    struct Record {
        var fields: [String]
        var line: Int
    }

    /// Splits `text` into records. Accepts CRLF, LF and lone CR line ends, a
    /// leading byte-order mark, and quoted fields containing commas, doubled
    /// quotes and line breaks. Blank lines produce no record.
    static func parse(_ text: String) throws -> [Record] {
        var records: [Record] = []
        var fields: [String] = []
        var field = String.UnicodeScalarView()
        var line = 1, recordLine = 1
        var inQuotes = false, fieldWasQuoted = false
        var scalars = Array(text.unicodeScalars)
        if scalars.first == "\u{FEFF}" { scalars.removeFirst() }

        func endField() {
            fields.append(String(field))
            field = String.UnicodeScalarView()
            fieldWasQuoted = false
        }
        func endRecord() {
            endField()
            if !(fields.count == 1 && fields[0].isEmpty) {
                records.append(Record(fields: fields, line: recordLine))
            }
            fields = []
        }

        var i = 0
        while i < scalars.count {
            let s = scalars[i]
            if inQuotes {
                if s == "\"" {
                    if i + 1 < scalars.count, scalars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    if s == "\n" || (s == "\r" && (i + 1 >= scalars.count || scalars[i + 1] != "\n")) {
                        line += 1
                    }
                    field.append(s)
                }
            } else {
                switch s {
                case "\"" where field.isEmpty && !fieldWasQuoted:
                    inQuotes = true
                    fieldWasQuoted = true
                case ",":
                    endField()
                case "\r", "\n":
                    if s == "\r", i + 1 < scalars.count, scalars[i + 1] == "\n" { i += 1 }
                    endRecord()
                    line += 1
                    recordLine = line
                default:
                    field.append(s)
                }
            }
            i += 1
        }
        if inQuotes { throw MemoryChannelCSVError.unterminatedQuote(line: recordLine) }
        if !field.isEmpty || !fields.isEmpty || fieldWasQuoted { endRecord() }
        return records
    }

    /// `field`, quoted when it contains a comma, quote or line break.
    static func quoted(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Hertz as MHz with six decimals: `145500000` → `145.500000`.
    static func megahertz(_ hz: UInt64) -> String {
        let fraction = String(hz % 1_000_000)
        return "\(hz / 1_000_000)." + String(repeating: "0", count: 6 - fraction.count) + fraction
    }

    /// MHz text to hertz without floating-point error, rounding digits past
    /// the sixth decimal to the nearest hertz. `nil` for anything but
    /// unsigned decimal digits with at most one point.
    static func hertz(_ text: String) -> UInt64? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), !(parts[0].isEmpty && parts.count == 1) else { return nil }
        let whole = parts[0], fraction = parts.count == 2 ? parts[1] : ""
        guard !(whole.isEmpty && fraction.isEmpty),
              (whole + fraction).allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        let megahertz = whole.isEmpty ? 0 : UInt64(whole)
        let digits = Array(fraction)
        let micro = String(digits.prefix(6)) + String(repeating: "0", count: max(0, 6 - digits.count))
        guard let megahertz, let hz = UInt64(micro),
              megahertz <= (UInt64.max - 1_000_001) / 1_000_000 else { return nil }
        let roundUp = digits.count > 6 && digits[6] >= "5"
        return megahertz * 1_000_000 + hz + (roundUp ? 1 : 0)
    }
}
