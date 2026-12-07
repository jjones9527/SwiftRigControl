import Foundation

// MARK: - Native channel write (thd72_set_channel, thd74_set_channel)
//
// `thd72_set_channel` (thd72.c:1269) is a stub that answers -RIG_EINVAL for every
// input, so the TH-D72 and TH-D72A always answer RPRT -1. `thd74_set_channel`
// (thd74.c:2148) answers -RIG_ENIMPL (RPRT -4) for anything but the TH-D75.
//
// TH-D75, in Hamlib's order (each failure RPRT -1 unless noted):
//   channel 0...999; a frequency of 0 erases: `ME %03d,` must echo `ME %03d`, and a following
//   `ME %03d` read must answer `N` (RPRT -8 otherwise).
//   Otherwise refused outright: frequency above 9 999 999 999 Hz, a negative offset, a name,
//   any function but REV, any flag but skip.
//   The current record is pulled (`ME %03d`); an `N` answer starts a fresh one (tone numbers 8,
//   call sign "CQCQCQ") whose transmit step follows the receive step. The frequency, REV and
//   lockout are then set, and the mode (a record already in mode 7 keeps it when D-STAR is asked
//   for; the width must be 0 or the mode's own), tuning step (fine table first, then the 12-entry
//   table), split (an odd split stores the transmit frequency in the offset field and needs
//   a matching or empty transmit mode and no REV; otherwise no transmit frequency, and the
//   shift and offset), and tones (`thd75_channel_tones_to_me`, thd74.c:2062) are applied.
//   The record is pushed with `ME ...` and the reply must name the same channel.
// The TH-D74 answers RPRT -4 (thd74.c:2157).

extension THD72Protocol: SupportsNativeChannelWrite {

    /// Writes a channel through the radio's own Hamlib `set_channel` routine (see ``SupportsNativeChannelWrite``).
    public func writeNativeChannel(_ channel: NativeChannel) async throws {
        switch family {
        case .thd72:
            throw RigError.invalidParameter("The TH-D72 backend cannot write channels")  // thd72.c:1273
        case .thd74:
            guard isTHD75 else { throw NativeChannelError.notImplemented }  // thd74.c:2157
        }
        guard (0...999).contains(channel.number) else { throw RigError.invalidParameter("Channel must be 0...999") }
        if channel.frequency == 0 {
            try await withCATTransaction { try await eraseMemoryRecord(channel.number) }
            return
        }
        guard channel.frequency.isFinite, channel.frequency > 0, channel.frequency <= 9_999_999_999,
              channel.offset >= 0, channel.name.isEmpty,
              channel.functions.allSatisfy({ $0 == "REV" }), !channel.dataFlag else {
            throw RigError.invalidParameter("The TH-D75 cannot store this channel")  // thd74.c:2178
        }

        try await withCATTransaction {
            var isNew = false
            var record: THD7XMemoryRecord
            if let pulled = try await pullMemoryRecord(channel.number) {
                record = pulled
            } else {
                record = THD7XMemoryRecord()
                record.channel = channel.number
                record.toneIndex = 8
                record.ctcssIndex = 8
                record.urcall = "CQCQCQ"
                isNew = true
            }
            record.frequency = UInt64(channel.frequency.rounded())
            record.reverseEnabled = channel.functions.contains("REV")
            record.lockoutEnabled = channel.skip
            try Self.applyMode(channel, to: &record)
            try Self.applyStep(channel.tuningStep, isNew: isNew, to: &record)
            try Self.applySplit(channel, to: &record)
            try Self.applyTones(channel, to: &record)

            guard let command = record.serialized() else { throw RigError.invalidParameter("Invalid TH-D75 record") }
            try await sendCommand(command)
            let reply = try await receiveResponse()
            guard !["?", "N", "E"].contains(reply) else { throw RigError.commandFailed("Radio rejected \(command)") }
            guard let acknowledged = THD7XMemoryRecord(parsing: reply), acknowledged.channel == record.channel else {
                throw RigError.invalidResponse  // thd74.c:421
            }
        }
    }

    /// `thd75_erase_me` (thd74.c:427).
    private func eraseMemoryRecord(_ number: Int) async throws {
        let command = String(format: "ME %03d,", number)
        try await sendCommand(command)
        let reply = try await receiveResponse()
        guard !["?", "N", "E"].contains(reply) else { throw RigError.commandFailed("Radio rejected \(command)") }
        guard reply == String(format: "ME %03d", number) else { throw RigError.invalidResponse }
        guard try await pullMemoryRecord(number) == nil else { throw RigError.invalidResponse }
    }

    /// `thd75_channel_mode_to_me` and the width check (thd74.c:1948, 2216).
    private static func applyMode(_ channel: NativeChannel, to record: inout THD7XMemoryRecord) throws {
        if !(record.mode == 7 && channel.mode == "D-STAR") {
            guard let index = channelModes.firstIndex(of: channel.mode) else {
                throw RigError.invalidParameter("Unsupported mode '\(channel.mode)'")
            }
            record.mode = index
        }
        guard channel.width == 0 || channel.width == channelWidths[record.mode] else {
            throw RigError.invalidParameter("Width does not match the mode")
        }
    }

    /// `thd75_channel_step_to_me` (thd74.c:1968).
    private static func applyStep(_ step: Int, isNew: Bool, to record: inout THD7XMemoryRecord) throws {
        if let fine = fineSteps.firstIndex(of: step) {
            record.fineEnabled = true
            record.fineStep = fine
        } else if let index = steps.firstIndex(of: step) {
            record.fineEnabled = false
            record.rxStep = index
            if isNew { record.txStep = index }
        } else {
            throw RigError.invalidParameter("Unsupported tuning step \(step)")
        }
    }

    /// `thd75_channel_split_to_me` (thd74.c:2001).
    private static func applySplit(_ channel: NativeChannel, to record: inout THD7XMemoryRecord) throws {
        if channel.split {
            guard channel.txFrequency.isFinite, channel.txFrequency > 0, channel.txFrequency <= 9_999_999_999,
                  channel.txMode.isEmpty || channel.txMode == "None" || channel.txMode == channel.mode,
                  !channel.functions.contains("REV") else {
                throw RigError.invalidParameter("Invalid split")
            }
            record.oddSplitEnabled = true
            record.offset = UInt64(channel.txFrequency.rounded())
            record.shift = 0
            return
        }
        guard channel.txFrequency == 0 else { throw RigError.invalidParameter("A transmit frequency needs a split") }
        record.oddSplitEnabled = false
        record.offset = UInt64(channel.offset)
        record.shift = channel.shift == "+" ? 1 : channel.shift == "-" ? 2 : 0
    }

    /// `thd75_channel_tones_to_me` (thd74.c:2062).
    private static func applyTones(_ channel: NativeChannel, to record: inout THD7XMemoryRecord) throws {
        func index(_ tone: Int, in list: [Int]) throws -> Int {
            guard tone != 0 else { return -1 }
            guard let found = list.firstIndex(of: tone) else { throw RigError.invalidParameter("Unsupported tone") }
            return found
        }
        let tone = try index(channel.ctcssTone, in: KenwoodChannelTables.kenwood42CTCSS)
        let ctcss = try index(channel.ctcssSquelch, in: KenwoodChannelTables.kenwood42CTCSS)
        let dcsCode = try index(channel.dcsCode, in: KenwoodChannelTables.commonDCS)
        let dcsSql = try index(channel.dcsSquelch, in: KenwoodChannelTables.commonDCS)
        record.toneEnabled = false
        record.ctcssEnabled = false
        record.dcsEnabled = false
        record.crossEnabled = false
        record.crossSelector = 0
        if tone >= 0 { record.toneIndex = tone }
        if ctcss >= 0 { record.ctcssIndex = ctcss }
        if tone >= 0 && ctcss >= 0 && dcsCode < 0 && dcsSql < 0 {
            (record.crossEnabled, record.crossSelector) = (true, 3)
        } else if tone >= 0 && dcsSql >= 0 && ctcss < 0 && dcsCode < 0 {
            (record.crossEnabled, record.crossSelector, record.dcsIndex) = (true, 1, dcsSql)
        } else if dcsCode >= 0 && ctcss >= 0 && tone < 0 && dcsSql < 0 {
            (record.crossEnabled, record.crossSelector, record.dcsIndex) = (true, 2, dcsCode)
        } else if dcsCode >= 0 && dcsSql < 0 && tone < 0 && ctcss < 0 {
            (record.crossEnabled, record.crossSelector, record.dcsIndex) = (true, 0, dcsCode)
        } else if dcsSql >= 0 && (dcsCode < 0 || dcsCode == dcsSql) && tone < 0 && ctcss < 0 {
            (record.dcsEnabled, record.dcsIndex) = (true, dcsSql)
        } else if tone >= 0 && ctcss < 0 && dcsCode < 0 && dcsSql < 0 {
            record.toneEnabled = true
        } else if ctcss >= 0 && tone < 0 && dcsCode < 0 && dcsSql < 0 {
            record.ctcssEnabled = true
        } else if tone >= 0 || ctcss >= 0 || dcsCode >= 0 || dcsSql >= 0 {
            throw RigError.invalidParameter("Unsupported tone combination")
        }
    }
}
