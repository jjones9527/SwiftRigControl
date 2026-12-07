import Foundation

/// The TH-D74/TH-D75 `ME` memory record (Hamlib `thd7x_me_record`, thd7x.h:46) with
/// the strict parser and serializer of `thd7x.c` (`thd7x_parse_me` at :388,
/// `thd7x_serialize_me` at :467). Every field is range-checked on both paths.
struct THD7XMemoryRecord: Equatable {
    var channel = 0
    var frequency: UInt64 = 0
    var offset: UInt64 = 0
    var rxStep = 0
    var txStep = 0
    var mode = 0
    var fineEnabled = false
    var fineStep = 0
    var toneEnabled = false
    var ctcssEnabled = false
    var dcsEnabled = false
    var crossEnabled = false
    var reverseEnabled = false
    var oddSplitEnabled = false
    var shift = 0
    var toneIndex = 0
    var ctcssIndex = 0
    var dcsIndex = 0
    var crossSelector = 0
    var urcall = ""
    var digitalSquelchType = 0
    var digitalSquelchCode = 0
    var lockoutEnabled = false

    static let maximumFrequency: UInt64 = 9_999_999_999

    /// `thd7x_parse_me`: any deviation is RIG_EPROTO (`RigError.invalidResponse`).
    init?(parsing reply: String) {
        var text = Substring(reply)
        if text.last == "\r" { text = text.dropLast() }
        guard text.hasPrefix("ME ") else { return nil }
        let fields = text.dropFirst(3).split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 23 else { return nil }

        func decimal(_ index: Int, width: Int, maximum: UInt64) -> UInt64? {
            let field = fields[index]
            guard field.count == width, field.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let value = UInt64(field), value <= maximum else { return nil }
            return value
        }
        func step(_ index: Int) -> Int? {
            guard fields[index].count == 1, let character = fields[index].first else { return nil }
            if let digit = character.wholeNumberValue, character.isASCII { return digit }
            if character == "A" { return 10 }
            if character == "B" { return 11 }
            return nil
        }
        guard let channel = decimal(0, width: 3, maximum: 999),
              let frequency = decimal(1, width: 10, maximum: Self.maximumFrequency),
              let offset = decimal(2, width: 10, maximum: Self.maximumFrequency),
              let rxStep = step(3), let txStep = step(4), let mode = decimal(5, width: 1, maximum: 9),
              let fine = decimal(6, width: 1, maximum: 1), let fineStep = decimal(7, width: 1, maximum: 3),
              let tone = decimal(8, width: 1, maximum: 1), let ctcss = decimal(9, width: 1, maximum: 1),
              let dcs = decimal(10, width: 1, maximum: 1), let cross = decimal(11, width: 1, maximum: 1),
              let reverse = decimal(12, width: 1, maximum: 1), let odd = decimal(13, width: 1, maximum: 1),
              let shift = decimal(14, width: 1, maximum: 3),
              let toneIndex = decimal(15, width: 2, maximum: 41), let ctcssIndex = decimal(16, width: 2, maximum: 41),
              let dcsIndex = decimal(17, width: 3, maximum: 103), let selector = decimal(18, width: 1, maximum: 3),
              fields[19].count <= 8, !fields[19].contains(where: { $0 == "\0" || $0 == "\r" || $0 == "\n" }),
              let squelchType = decimal(20, width: 1, maximum: 2), let squelchCode = decimal(21, width: 2, maximum: 99),
              let lockout = decimal(22, width: 1, maximum: 1) else { return nil }
        self.channel = Int(channel)
        self.frequency = frequency
        self.offset = offset
        self.rxStep = rxStep
        self.txStep = txStep
        self.mode = Int(mode)
        fineEnabled = fine == 1
        self.fineStep = Int(fineStep)
        toneEnabled = tone == 1
        ctcssEnabled = ctcss == 1
        dcsEnabled = dcs == 1
        crossEnabled = cross == 1
        reverseEnabled = reverse == 1
        oddSplitEnabled = odd == 1
        self.shift = Int(shift)
        self.toneIndex = Int(toneIndex)
        self.ctcssIndex = Int(ctcssIndex)
        self.dcsIndex = Int(dcsIndex)
        crossSelector = Int(selector)
        urcall = fields[19]
        digitalSquelchType = Int(squelchType)
        digitalSquelchCode = Int(squelchCode)
        lockoutEnabled = lockout == 1
    }

    init() {}

    /// `thd7x_serialize_me`, or nil where `thd7x_me_valid` answers RIG_EINVAL.
    func serialized() -> String? {
        guard (0...999).contains(channel), frequency <= Self.maximumFrequency, offset <= Self.maximumFrequency,
              (0...11).contains(rxStep), (0...11).contains(txStep), (0...9).contains(mode), (0...3).contains(fineStep),
              (0...3).contains(shift), (0...41).contains(toneIndex), (0...41).contains(ctcssIndex),
              (0...103).contains(dcsIndex), (0...3).contains(crossSelector), (0...2).contains(digitalSquelchType),
              (0...99).contains(digitalSquelchCode), urcall.count <= 8,
              !urcall.contains(where: { $0 == "," || $0 == "\r" || $0 == "\n" }) else { return nil }
        func flag(_ value: Bool) -> String { value ? "1" : "0" }
        func code(_ step: Int) -> String { step < 10 ? String(step) : String(UnicodeScalar(UInt8(55 + step))) }
        return String(format: "ME %03d,%010llu,%010llu,", channel, frequency, offset) + code(rxStep) + "," + code(txStep)
            + ",\(mode),\(flag(fineEnabled)),\(fineStep),\(flag(toneEnabled)),\(flag(ctcssEnabled)),\(flag(dcsEnabled)),"
            + "\(flag(crossEnabled)),\(flag(reverseEnabled)),\(flag(oddSplitEnabled)),\(shift),"
            + String(format: "%02d,%02d,%03d,", toneIndex, ctcssIndex, dcsIndex) + "\(crossSelector),\(urcall),"
            + "\(digitalSquelchType)," + String(format: "%02d,", digitalSquelchCode) + flag(lockoutEnabled)
    }
}
