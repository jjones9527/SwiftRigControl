import Foundation

// MARK: - Native channel read (thd74_get_channel, thd74.c:2388)
//
// TH-D74 and TH-D75 (the TH-D72/D72A read is below). A memory channel is `ME %03d`, parsed by the strict `thd7x_parse_me`
// codec (``THD7XMemoryRecord``); an `N` answer is RIG_ENAVAIL, so an empty channel is RPRT -11.
// `thd74_channel_from_me` (thd74.c:2339) then reports:
//
//   mode and width from `thd74_mode_table` / `thd74_width_table` (the transmit side repeats them),
//   the tuning step from the fine table when fine step is on, else the 12-entry table by receive step,
//   REV from the reverse flag, the skip flag from lockout, and no name,
//   an odd split as the transmit frequency (the offset field) with no shift or offset,
//   otherwise the shift (3 reads as none) and offset,
//   tones through `thd74_channel_tones` (thd74.c:2254): a cross selector 0...3 picks the tone/DCS pairing,
//   else each enabled flag reports its own tone, squelch tone or DCS code (which fills both DCS fields).
//
// `read_only` is ignored by the backend. A VFO target would read `FO` of the band; that is not
// ported and answers RPRT -11.

extension THD72Protocol: SupportsNativeChannelRead {

    /// `thd72_get_channel` answers RIG_ENIMPL for `read_only = 0` (thd72.c:1455); `thd74_get_channel` ignores it.
    public var refusesWritableChannelRead: Bool { family == .thd72 }

    /// `thd74_mode_table` (thd74.c:81); indexes 1 and 7 are both D-STAR.
    static let channelModes = ["FM", "D-STAR", "AM", "LSB", "USB", "CW", "FMN", "D-STAR", "WFM", "CWR"]
    /// `thd74_width_table` (thd74.c:95).
    static let channelWidths = [14000, 6000, 9000, 2700, 2700, 500, 7000, 6000, 150_000, 500]
    /// `thd74tuningstep_fine` and `thd74tuningstep` (thd74.c:116, 124).
    static let fineSteps = [20, 100, 500, 1000]
    static let steps = [5000, 6250, 8330, 9000, 10000, 12500, 15000, 20000, 25000, 30000, 50000, 100_000]

    /// Reads a channel through the radio's own Hamlib `get_channel` routine (see ``SupportsNativeChannelRead``).
    public func readNativeChannel(_ number: Int, isMemory: Bool) async throws -> NativeChannel {
        guard isMemory else { throw RigError.unsupportedOperation("VFO channel reads are not implemented") }
        guard let channel = try await readChannelContents(number) else {
            throw RigError.unsupportedOperation("Channel \(number) is empty")  // `N`: RIG_ENAVAIL
        }
        return channel
    }

    /// The model's `get_channel` read of memory `number`, nil for an empty channel (the radio's `N`).
    func readChannelContents(_ number: Int) async throws -> NativeChannel? {
        if family == .thd72 { return try await readTHD72Channel(number) }
        guard let record = try await withCATTransaction({ try await pullMemoryRecord(number) }) else {
            return nil  // thd74_pull_me: RIG_ENAVAIL
        }
        var channel = NativeChannel(number: record.channel, frequency: Double(record.frequency))
        channel.mode = Self.channelModes[record.mode]
        channel.width = Self.channelWidths[record.mode]
        channel.txMode = channel.mode
        channel.txWidth = channel.width
        channel.tuningStep = record.fineEnabled ? Self.fineSteps[record.fineStep] : Self.steps[record.rxStep]
        if record.reverseEnabled { channel.functions.append("REV") }
        channel.skip = record.lockoutEnabled
        if record.oddSplitEnabled {
            channel.split = true
            channel.txFrequency = Double(record.offset)
        } else {
            channel.shift = ["+", "-"][safe: record.shift - 1] ?? "None"
            channel.offset = Int(record.offset)
        }
        let tones = KenwoodChannelTables.kenwood42CTCSS
        let dcs = KenwoodChannelTables.commonDCS
        if record.crossEnabled {
            switch record.crossSelector {
            case 0: channel.dcsCode = dcs[record.dcsIndex]
            case 1: (channel.ctcssTone, channel.dcsSquelch) = (tones[record.toneIndex], dcs[record.dcsIndex])
            case 2: (channel.dcsCode, channel.ctcssSquelch) = (dcs[record.dcsIndex], tones[record.ctcssIndex])
            default: (channel.ctcssTone, channel.ctcssSquelch) = (tones[record.toneIndex], tones[record.ctcssIndex])
            }
        } else {
            if record.toneEnabled { channel.ctcssTone = tones[record.toneIndex] }
            if record.ctcssEnabled { channel.ctcssSquelch = tones[record.ctcssIndex] }
            if record.dcsEnabled { (channel.dcsCode, channel.dcsSquelch) = (dcs[record.dcsIndex], dcs[record.dcsIndex]) }
        }
        return channel
    }

    /// `thd74_pull_me` (thd74.c:365): nil for the radio's `N` (RIG_ENAVAIL).
    func pullMemoryRecord(_ number: Int) async throws -> THD7XMemoryRecord? {
        guard (0...999).contains(number) else { throw RigError.invalidParameter("Channel must be 0...999") }
        let command = String(format: "ME %03d", number)
        try await sendCommand(command)
        let reply = try await receiveResponse()
        switch reply {
        case "N": return nil
        case "?": throw RigError.commandFailed("Radio rejected \(command)")
        case "E": throw RigError.serialPortError("Radio reported a communication error for \(command)")
        default: break
        }
        guard let record = THD7XMemoryRecord(parsing: reply), record.channel == number else { throw RigError.invalidResponse }
        return record
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

// MARK: - TH-D72 / TH-D72A (thd72_get_channel, thd72.c:1390)
//
// `ME %03d` then `MN %03d`. `thd72_parse_channel` (thd72.c:1275) reads the text after `ME nnn,` at fixed
// offsets, not by field: frequency from 0, step digit at 11, shift digit at 13, tone / TSQL / DCS status
// digits at 17, 19, 21 and their numbers at 25, 28, 31 (a status other than `0` needs a number there,
// else RIG_EPROTO), offset from 37, mode digit at 46. The tone numbers index `kenwood42_ctcss_list`
// directly (1...41 only, so 0 = 67.0 Hz reads as no tone, as in Hamlib) and the DCS number is the code
// itself. These offsets are Hamlib's; they disagree with this library's own `KenwoodFOLayout.thd72` for
// the tone fields, so the port follows Hamlib. A TH-D72A bench read (2026-12-25, channels 1-8) agrees:
// the tone number is a 0-based index (12 = 100.0 Hz, 21 = 136.5 Hz), shift 1 is + and 2 is -, mode 0 is
// FM. The name is the text after `MN nnn,`.

extension THD72Protocol {

    /// `thd72_get_channel` for a memory; nil for an empty channel.
    func readTHD72Channel(_ number: Int) async throws -> NativeChannel? {
        guard (0...999).contains(number) else { throw RigError.invalidParameter("Channel must be 0...999") }
        return try await withCATTransaction {
            let command = String(format: "ME %03d", number)
            try await sendCommand(command)
            let reply = try await receiveResponse()
            switch reply {
            case "N": return nil  // RIG_ENAVAIL (kenwood.c:578-586)
            case "?", "E": throw RigError.commandFailed("Radio rejected \(command)")
            default: break
            }
            var channel = try Self.parseTHD72Channel(Array(reply.dropFirst(7)), number: number)
            let nameCommand = String(format: "MN %03d", number)
            try await sendCommand(nameCommand)
            let nameReply = try await receiveResponse()
            guard !["N", "?", "E"].contains(nameReply) else { throw RigError.commandFailed("Radio rejected \(nameCommand)") }
            channel.name = String(nameReply.dropFirst(7))
            return channel
        }
    }

    static func parseTHD72Channel(_ data: [Character], number: Int) throws -> NativeChannel {
        func at(_ index: Int) -> Character { data.indices.contains(index) ? data[index] : "\0" }
        /// C's `sscanf("%d")` / `%ld` at an offset.
        func scan(_ index: Int, allowDecimal: Bool = false) -> Double? {
            var i = index
            while data.indices.contains(i), data[i].isWhitespace { i += 1 }
            var text = ""
            if data.indices.contains(i), data[i] == "-" || data[i] == "+" { text.append(data[i]); i += 1 }
            while data.indices.contains(i), data[i].isASCII, data[i].isNumber || (allowDecimal && data[i] == ".") {
                text.append(data[i]); i += 1
            }
            return Double(text)
        }
        guard let frequency = scan(0, allowDecimal: true), let offset = scan(37) else { throw RigError.invalidResponse }
        var channel = NativeChannel(number: number, frequency: frequency)
        if let mode = at(46).wholeNumberValue, at(46).isASCII, mode <= 2 {
            channel.mode = ["FM", "FMN", "AM"][mode]
            channel.width = [10000, 5000, 10000][mode]
        }
        if let step = at(11).wholeNumberValue, at(11).isASCII {
            channel.tuningStep = [5000, 6250, 0, 10000, 12500, 15000, 20000, 25000, 30000, 50000, 100_000][step]
        }
        if let shift = at(13).wholeNumberValue, at(13).isASCII, shift <= 2 { channel.shift = ["None", "+", "-"][shift] }
        channel.offset = Int(offset)
        let tones = KenwoodChannelTables.kenwood42CTCSS
        if at(17) != "0" {
            guard let number = scan(25) else { throw RigError.invalidResponse }
            if number > 0, number < 42 { channel.ctcssTone = tones[Int(number)] }
        }
        if at(19) != "0" {
            guard let number = scan(28) else { throw RigError.invalidResponse }
            if number > 0, number < 42 { channel.ctcssSquelch = tones[Int(number)] }
        }
        if at(21) != "0" {
            guard let code = scan(31) else { throw RigError.invalidResponse }
            channel.dcsCode = Int(code)
        }
        return channel
    }
}
