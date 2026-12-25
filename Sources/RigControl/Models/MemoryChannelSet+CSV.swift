import Foundation

// CSV interchange for MemoryChannelSet in the CHIRP generic CSV column set,
// the format most programming tools read and write. Written from the
// format's published shape, not tested against a particular CHIRP release.
// The JSON form (MemoryChannelSet.swift) is unaffected.

/// One row-level note from a CSV import: a row that was skipped, or a value
/// that could not be kept.
public struct MemoryChannelCSVIssue: Sendable, Equatable {

    /// Line on which the row starts (1 is the header).
    public let line: Int

    /// The row's `Location`, when it could be read.
    public let location: Int?

    /// What happened, in English.
    public let message: String

    /// Creates an issue.
    ///
    /// - Parameters:
    ///   - line: Line on which the row starts.
    ///   - location: The row's channel number, if known.
    ///   - message: Description of the issue.
    public init(line: Int, location: Int?, message: String) {
        self.line = line
        self.location = location
        self.message = message
    }
}

/// The result of ``MemoryChannelSet/importCSV(_:)``: the channels read, the
/// rows that were skipped, and the values that were dropped or approximated.
public struct MemoryChannelCSVImport: Sendable, Equatable {

    /// The channels that were read.
    public let channelSet: MemoryChannelSet

    /// Rows not imported, with the reason (unreadable frequency, unknown mode,
    /// duplicate location, ...).
    public let skippedRows: [MemoryChannelCSVIssue]

    /// Rows imported with a value dropped or approximated (a reversed tone
    /// mode, a `DIG` mode read as DATA-USB, ...).
    public let warnings: [MemoryChannelCSVIssue]
}

/// Why a CSV file could not be imported.
public enum MemoryChannelCSVError: Error, Sendable, Equatable {

    /// The header lacks required columns (`Location`, `Frequency`, `Mode`).
    case missingColumns([String])

    /// A quoted field is not closed before the end of the file.
    case unterminatedQuote(line: Int)

    /// ``MemoryChannelSet/init(csv:)`` only: a row could not be imported.
    case rowSkipped(MemoryChannelCSVIssue)
}

extension MemoryChannelSet {

    /// The CHIRP generic CSV header that ``csvString()`` writes, in order.
    public static let csvColumns: [String] = [
        "Location", "Name", "Frequency", "Duplex", "Offset", "Tone", "rToneFreq", "cToneFreq",
        "DtcsCode", "DtcsPolarity", "RxDtcsCode", "CrossMode", "Mode", "TStep", "Skip", "Power",
        "Comment", "URCALL", "RPT1CALL", "RPT2CALL", "DVCODE",
    ]

    /// Encodes the set as CHIRP-compatible generic CSV.
    ///
    /// One row per channel in channel-number order, after the
    /// ``csvColumns`` header, with RFC 4180 quoting and CRLF line endings.
    /// Frequencies and offsets are in MHz with six decimals.
    ///
    /// The format cannot carry everything a ``MemoryChannel`` holds:
    ///
    /// - `lockout`, `filterSelection`, `dataMode` and `powerLevel` are not
    ///   written; nor is ``radioName``.
    /// - Data sub-modes are written as their voice mode (DATA-USB as `USB`,
    ///   DATA-FM as `FM`, ...); AM-S as `AM`; PSK, PSK-R, dPMR, NXDN and DCR
    ///   as `DIG`.
    /// - A DCS code wins over tones; a duplex offset is written only when
    ///   split is off.
    /// - `TStep` is always `5.00`, and `Power`, `Comment` and the D-STAR
    ///   call-sign columns are empty.
    ///
    /// ```swift
    /// try set.csvString().write(to: url, atomically: true, encoding: .utf8)
    /// ```
    ///
    /// - Returns: The CSV text.
    public func csvString() -> String {
        var lines = [Self.csvColumns.joined(separator: ",")]
        for channel in channels {
            lines.append(CSVRow(channel).fields.map(CSVText.quoted).joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    /// Reads CHIRP-compatible generic CSV, refusing the file if any row cannot
    /// be imported.
    ///
    /// Use ``importCSV(_:)`` to keep the readable rows and see the others.
    /// Values that are dropped or approximated (see ``importCSV(_:)``) do not
    /// fail this initializer.
    ///
    /// ```swift
    /// let set = try MemoryChannelSet(csv: String(contentsOf: url, encoding: .utf8))
    /// ```
    ///
    /// - Parameter csv: The CSV text.
    /// - Throws: ``MemoryChannelCSVError``.
    public init(csv: String) throws {
        let result = try Self.importCSV(csv)
        if let first = result.skippedRows.first { throw MemoryChannelCSVError.rowSkipped(first) }
        self = result.channelSet
    }

    /// Reads CHIRP-compatible generic CSV, skipping rows it cannot import.
    ///
    /// Columns are found by header name (case-insensitive), so their order
    /// does not matter and unknown columns are ignored. `Location`,
    /// `Frequency` and `Mode` are required. A UTF-8 byte-order mark, CRLF or
    /// LF line endings, and RFC 4180 quoting (commas, quotes and line breaks
    /// inside quoted fields) are accepted. Blank lines are ignored.
    ///
    /// A row is skipped when its location, frequency or offset cannot be
    /// read, its mode has no ``Mode`` (`Auto`, `DMR`, anything unknown), or
    /// its location repeats an earlier row. A row is imported with a warning
    /// when it carries a value ``MemoryChannel`` cannot hold: `Duplex` `off`
    /// (transmit inhibit), reversed or cross tone modes other than
    /// `Tone->Tone`, `Tone->` and `->Tone`, a DCS polarity other than `NN` or
    /// a different receive DCS code, `Skip` `P`; or a mode that is
    /// approximated: `DIG` as DATA-USB, `PKT` as DATA-FM, `NCW` / `NCWR` as
    /// CW / CW-R. `TStep`, `Power`, `Comment` and the D-STAR call-sign
    /// columns are ignored.
    ///
    /// ```swift
    /// let result = try MemoryChannelSet.importCSV(text)
    /// for issue in result.skippedRows { print("line \(issue.line): \(issue.message)") }
    /// let set = result.channelSet
    /// ```
    ///
    /// - Parameter csv: The CSV text.
    /// - Returns: The channels, skipped rows and warnings.
    /// - Throws: ``MemoryChannelCSVError/missingColumns(_:)`` or
    ///   ``MemoryChannelCSVError/unterminatedQuote(line:)``; individual rows
    ///   never throw.
    public static func importCSV(_ csv: String) throws -> MemoryChannelCSVImport {
        let records = try CSVText.parse(csv)
        guard let header = records.first else {
            throw MemoryChannelCSVError.missingColumns(["Location", "Frequency", "Mode"])
        }
        var columns: [String: Int] = [:]
        for (index, name) in header.fields.enumerated() {
            let key = name.trimmingCharacters(in: .whitespaces).lowercased()
            if columns[key] == nil { columns[key] = index }
        }
        let missing = ["Location", "Frequency", "Mode"].filter { columns[$0.lowercased()] == nil }
        guard missing.isEmpty else { throw MemoryChannelCSVError.missingColumns(missing) }

        var set = MemoryChannelSet()
        var skipped: [MemoryChannelCSVIssue] = []
        var warnings: [MemoryChannelCSVIssue] = []
        for record in records.dropFirst() {
            let row = CSVRowReader(record: record, columns: columns)
            switch row.read() {
            case .failure(let issue):
                skipped.append(issue)
            case .success(let channel, let notes):
                guard set[channel.number] == nil else {
                    skipped.append(row.issue("Location \(channel.number) repeats an earlier row"))
                    continue
                }
                set.insert(channel)
                warnings += notes.map(row.issue)
            }
        }
        return MemoryChannelCSVImport(channelSet: set, skippedRows: skipped, warnings: warnings)
    }
}

// MARK: - Export row

/// One channel as CSV fields, in ``MemoryChannelSet/csvColumns`` order.
private struct CSVRow {
    let fields: [String]

    init(_ c: MemoryChannel) {
        var duplex = "", offset: UInt64 = 0
        if c.splitEnabled == true, let tx = c.txFrequency {
            duplex = "split"
            offset = tx
        } else if let shift = c.duplexOffset, shift != 0 {
            duplex = shift > 0 ? "+" : "-"
            offset = UInt64(shift.magnitude)
        }

        var tone = "", rTone = 88.5, cTone = 88.5, dcs = 23
        if let code = c.dcsCode {
            tone = "DTCS"
            dcs = code
        } else if let squelch = c.toneSqelchFrequency {
            cTone = squelch
            if let encode = c.toneFrequency, encode != squelch {
                tone = "Cross"
                rTone = encode
            } else {
                tone = "TSQL"
            }
        } else if let encode = c.toneFrequency {
            tone = "Tone"
            rTone = encode
        }
        let dcsText = String(format: "%03d", dcs)

        fields = [
            String(c.number), c.name ?? "", CSVText.megahertz(c.frequency), duplex,
            CSVText.megahertz(offset), tone, String(format: "%.1f", rTone),
            String(format: "%.1f", cTone), dcsText, "NN", dcsText, "Tone->Tone",
            CSVModeNames.name(for: c.mode), "5.00", c.skipScan == true ? "S" : "", "",
            "", "", "", "", "",
        ]
    }
}

// MARK: - Import row

/// Reads one record into a ``MemoryChannel``.
private struct CSVRowReader {
    let record: CSVText.Record
    let columns: [String: Int]

    /// The field under `column`, untrimmed; empty when absent.
    func raw(_ column: String) -> String {
        guard let index = columns[column.lowercased()], index < record.fields.count else { return "" }
        return record.fields[index]
    }

    /// The field under `column` without surrounding spaces.
    func value(_ column: String) -> String {
        raw(column).trimmingCharacters(in: .whitespaces)
    }

    var location: Int? { Int(value("Location")) }

    func issue(_ message: String) -> MemoryChannelCSVIssue {
        MemoryChannelCSVIssue(line: record.line, location: location, message: message)
    }

    enum Outcome {
        case success(MemoryChannel, notes: [String])
        case failure(MemoryChannelCSVIssue)
    }

    func read() -> Outcome {
        guard let number = location, number >= 0 else {
            return .failure(issue("Location \"\(value("Location"))\" is not a channel number"))
        }
        guard let frequency = CSVText.hertz(value("Frequency")), frequency > 0 else {
            return .failure(issue("Frequency \"\(value("Frequency"))\" is not a frequency in MHz"))
        }
        guard let (mode, modeNote) = CSVModeNames.mode(for: value("Mode")) else {
            return .failure(issue("Mode \"\(value("Mode"))\" has no SwiftRigControl equivalent"))
        }
        var notes: [String] = modeNote.map { [$0] } ?? []

        var split: Bool?, tx: UInt64?, shift: Int?
        let offsetText = value("Offset")
        let offset = offsetText.isEmpty ? 0 : CSVText.hertz(offsetText)
        switch value("Duplex").lowercased() {
        case "":
            break
        case "+", "-", "split":
            guard let offset else {
                return .failure(issue("Offset \"\(offsetText)\" is not a frequency in MHz"))
            }
            let duplex = value("Duplex").lowercased()
            if duplex == "split" {
                split = true
                tx = offset
            } else if offset > 0 {
                guard offset <= UInt64(Int.max) else {
                    return .failure(issue("Offset \"\(offsetText)\" is too large"))
                }
                shift = duplex == "+" ? Int(offset) : -Int(offset)
            }
        case "off":
            notes.append("Duplex off (transmit inhibit) dropped")
        default:
            notes.append("Duplex \"\(value("Duplex"))\" not recognised; imported as simplex")
        }

        var tone: Double?, squelch: Double?, dcs: Int?
        let rTone = Double(value("rToneFreq")), cTone = Double(value("cToneFreq"))
        func requireTone(_ hz: Double?, _ column: String) -> Double? {
            if hz == nil { notes.append("\(column) \"\(value(column))\" is not a tone; tone dropped") }
            return hz
        }
        switch value("Tone") {
        case "":
            break
        case "Tone":
            tone = requireTone(rTone, "rToneFreq")
        case "TSQL":
            squelch = requireTone(cTone, "cToneFreq")
        case "DTCS":
            if let code = Int(value("DtcsCode")) {
                dcs = code
                let polarity = value("DtcsPolarity")
                if !polarity.isEmpty && polarity != "NN" {
                    notes.append("DCS polarity \(polarity) dropped")
                }
                if let rx = Int(value("RxDtcsCode")), rx != code {
                    notes.append("Receive DCS code \(value("RxDtcsCode")) dropped")
                }
            } else {
                notes.append("DtcsCode \"\(value("DtcsCode"))\" is not a code; tone dropped")
            }
        case "Cross":
            switch value("CrossMode") {
            case "Tone->Tone":
                tone = requireTone(rTone, "rToneFreq")
                squelch = requireTone(cTone, "cToneFreq")
            case "Tone->":
                tone = requireTone(rTone, "rToneFreq")
            case "->Tone":
                squelch = requireTone(cTone, "cToneFreq")
            default:
                notes.append("Cross mode \"\(value("CrossMode"))\" dropped")
            }
        default:
            notes.append("Tone mode \"\(value("Tone"))\" dropped")
        }

        var skip: Bool?
        switch value("Skip").uppercased() {
        case "": break
        case "S": skip = true
        default: notes.append("Skip \"\(value("Skip"))\" dropped")
        }

        let name = raw("Name")
        let channel = MemoryChannel(
            number: number, frequency: frequency, mode: mode,
            name: name.isEmpty ? nil : name,
            splitEnabled: split, txFrequency: tx,
            toneFrequency: tone, toneSqelchFrequency: squelch, dcsCode: dcs,
            duplexOffset: shift, skipScan: skip)
        return .success(channel, notes: notes)
    }
}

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
