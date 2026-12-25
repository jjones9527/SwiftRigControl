import Foundation

// MARK: - Native channel read (tmd710_get_channel, tmd710.c:2178)
//
// TM-D710(G) and TM-V71(A). `ME %03d` answers (after `ME `), comma-separated:
// channel (hex), frequency, step, shift, reverse, tone, CTCSS, DCS (all hex flags
// and indices), tone number, CTCSS number, DCS number, offset, mode, transmit
// frequency, an unknown field, lockout. `tmd710_scan_me` needs all sixteen or the
// read is RIG_ERJCTED. The name is `MN %03d` parsed with `%d,%30s`, so an empty
// name (no token after the comma) fails the whole read the same way.
//
// Everything is reported as `currVFO` (tmd710.c:2192), without a chan_list
// check, and the transmit frequency is always printed although the split flag
// stays off. The tone and CTCSS numbers index `kenwood42_ctcss_list` whether or
// not the tone is enabled; the DCS code is only reported as the squelch code.
// `read_only = 0` is refused before any I/O (Hamlib's backend ignores it).
// The radio's `N` to `ME` (an empty channel) is RIG_ENAVAIL in kenwood_transaction
// (tmd710.c:855, kenwood.c:578-586); through v1.6.0 it was reported as a rejection.

extension TMFamilyCAT: SupportsNativeChannelRead {

    /// Whether a VFO-target read must answer `-11`, as Hamlib's routine does (see ``SupportsNativeChannelRead``).
    public var refusesWritableChannelRead: Bool { false }

    /// Reads a channel through the radio's own Hamlib `get_channel` routine (see ``SupportsNativeChannelRead``).
    public func readNativeChannel(_ number: Int, isMemory: Bool) async throws -> NativeChannel {
        guard let channel = try await readChannelContents(number) else {
            throw RigError.unsupportedOperation("Channel \(number) is empty")  // RIG_ENAVAIL
        }
        return channel
    }

    /// `tmd710_get_channel` for channel `number`, nil for an empty channel (the radio's `N`).
    func readChannelContents(_ number: Int) async throws -> NativeChannel? {
        try await withCATTransaction { () -> NativeChannel? in
            try await sendCommand(String(format: "ME %03d", number))
            let reply = try await receiveResponse()
            if reply == "N" { return nil }
            guard reply.hasPrefix("ME ") else { throw RigError.commandFailed("Unexpected reply to ME") }
            let fields = reply.dropFirst(3).split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 16,
                  let frequency = Double(fields[1]), let step = Int(fields[2], radix: 16),
                  let shift = Int(fields[3], radix: 16), let reverse = Int(fields[4], radix: 16),
                  let tone = Int(fields[5], radix: 16), let ct = Int(fields[6], radix: 16),
                  let dcs = Int(fields[7], radix: 16), let toneIndex = Int(fields[8]),
                  let ctIndex = Int(fields[9]), let dcsIndex = Int(fields[10]), let offset = Int(fields[11]),
                  let modeIndex = Int(fields[12]), let txFrequency = Double(fields[13]) else {
                throw RigError.commandFailed("Unexpected reply to ME")  // tmd710.c:833
            }
            var channel = NativeChannel(number: number, isMemory: false, frequency: frequency)
            let modes: [(String, Int)] = [("FM", 15000), ("FMN", 5000), ("AM", 4000)]
            guard modes.indices.contains(modeIndex) else { throw RigError.invalidParameter("Illegal mode \(modeIndex)") }
            (channel.mode, channel.width) = modes[modeIndex]
            channel.tuningStep = Self.tuningSteps.indices.contains(step) ? Self.tuningSteps[step] : 0
            if tone != 0 { channel.functions.append("TONE") }
            if ct != 0 { channel.functions.append("TSQL") }
            if reverse != 0 { channel.functions.append("REV") }
            let tones = KenwoodChannelTables.kenwood42CTCSS
            channel.ctcssTone = tones.indices.contains(toneIndex) ? tones[toneIndex] : 0
            channel.ctcssSquelch = tones.indices.contains(ctIndex) ? tones[ctIndex] : 0
            if dcs != 0, KenwoodChannelTables.commonDCS.indices.contains(dcsIndex) {
                channel.dcsSquelch = KenwoodChannelTables.commonDCS[dcsIndex]
            }
            switch shift {
            case 0: break
            case 1: channel.shift = "+"
            case 2: channel.shift = "-"
            default: throw RigError.invalidParameter("Illegal shift \(shift)")  // tmd710.c:1801
            }
            channel.offset = offset
            channel.txFrequency = txFrequency

            try await sendCommand(String(format: "MN %03d", number))
            let nameReply = try await receiveResponse()
            let parts = nameReply.dropFirst(3).split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
            guard nameReply.hasPrefix("MN "), parts.count == 2,
                  let token = parts[1].split(whereSeparator: { $0.isWhitespace }).first else {
                throw RigError.commandFailed("Unexpected reply to MN")  // tmd710.c:907
            }
            channel.name = String(token.prefix(30))
            return channel
        }
    }

    /// The tuning-step table (tmd710.c:338 and 496).
    static let tuningSteps = [5000, 6250, 8330, 10000, 12500, 15000, 20000, 25000, 30000, 50000, 100_000]
}
