import Foundation

// MARK: - Native channel read (thd74_get_channel, thd74.c:2388)
//
// TH-D74 and TH-D75 (the TH-D72 reads are not ported: its FO layout in Hamlib disagrees with
// ``KenwoodFOLayout``). A memory channel is `ME %03d`, parsed by the strict `thd7x_parse_me`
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

    public var refusesWritableChannelRead: Bool { false }

    /// `thd74_mode_table` (thd74.c:81); indexes 1 and 7 are both D-STAR.
    static let channelModes = ["FM", "D-STAR", "AM", "LSB", "USB", "CW", "FMN", "D-STAR", "WFM", "CWR"]
    /// `thd74_width_table` (thd74.c:95).
    static let channelWidths = [14000, 6000, 9000, 2700, 2700, 500, 7000, 6000, 150_000, 500]
    /// `thd74tuningstep_fine` and `thd74tuningstep` (thd74.c:116, 124).
    static let fineSteps = [20, 100, 500, 1000]
    static let steps = [5000, 6250, 8330, 9000, 10000, 12500, 15000, 20000, 25000, 30000, 50000, 100_000]

    public func readNativeChannel(_ number: Int, isMemory: Bool) async throws -> NativeChannel {
        guard family == .thd74 else { throw RigError.unsupportedOperation("TH-D72 channel reads are not implemented") }
        guard isMemory else { throw RigError.unsupportedOperation("VFO channel reads are not implemented") }
        guard let record = try await withCATTransaction({ try await pullMemoryRecord(number) }) else {
            throw RigError.unsupportedOperation("Channel \(number) is empty")  // thd74_pull_me: RIG_ENAVAIL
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
