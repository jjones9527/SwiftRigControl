import Foundation

// MARK: - Native channel read (newcat_get_channel, newcat.c:7925)
//
// `MT<ch>;` on FT-991/FT-991A, FT-710 and FTDX-101D/MP, else `MR<ch>;` (the
// same choice newcat_set_mem makes). The reply is, with `o` = 0 for an 8-digit
// frequency and 1 for 9 digits (told apart by where the clarifier sign sits):
//
//   0-1 "MR"/"MT", 2-4 channel, 5..<13+o frequency, 13+o sign, 14+o..17+o clarifier,
//   18+o RX clarifier flag, 19+o TX clarifier flag, 20+o mode, 21+o memory flag,
//   22+o CTCSS mode (1 squelch, 2 tone), 23+o..24+o tone number, 25+o shift.
//
// P8 values other than 0, 1 and 2 (the CAT manuals list DCS modes there) are
// dropped by Hamlib (`newcat.c:8022-8039` at `ba5c3640c`): the channel reads
// with no tone. `readNativeChannel` (rigctl `h`) does the same. No FT-991A /
// FTDX-10 CAT manual is in this repository to confirm what each value means,
// so `getMemoryChannel` refuses such a channel instead of returning it as
// "no tone", where a backup / restore would write it back without its
// squelch (YaesuCATProtocol+MemoryChannels).
//
// A rejected read (`?;`) is an empty channel, not an error. The tone number
// indexes Hamlib's `common_ctcss_list`, which every newcat backend uses
// (e.g. `ft991.c:251`). Width stays 0 and nothing is written to the radio;
// Hamlib's `read_only = 0` mode is not implemented there either (RIG_ENIMPL).
// FTX-1 has its own `ftx1_get_channel`; see `YaesuCATProtocol+FTX1ChannelRead.swift`.

extension YaesuCATProtocol: SupportsNativeChannelRead {

    /// Whether a VFO-target read must answer `-11`, as Hamlib's routine does (see ``SupportsNativeChannelRead``).
    public var refusesWritableChannelRead: Bool { !quirks.usesFTX1PowerCommands }

    /// Reads a channel through the radio's own Hamlib `get_channel` routine (see ``SupportsNativeChannelRead``).
    public func readNativeChannel(_ number: Int, isMemory: Bool) async throws -> NativeChannel {
        if quirks.usesFTX1PowerCommands { return try await readFTX1Channel(number) }
        guard let model = receiverSettingsModel else {
            throw RigError.unsupportedOperation("Channel reads are not implemented for this radio")
        }
        guard let rows = HamlibChannelManifest.entries["Yaesu " + model.rawValue],
              rows.contains(where: { number >= $0.first && number <= $0.last }) else {
            throw RigError.unsupportedOperation("Channel \(number) is outside \(model.rawValue)'s memory list")
        }
        return try await readNewcatChannel(number, model: model).channel
    }

    /// `newcat_get_channel`'s record, with the raw P8 tone-mode digit (nil for an
    /// empty channel), which Hamlib reads only as 0, 1 or 2.
    func readNewcatChannel(
        _ number: Int, model: YaesuReceiverSettingsModel
    ) async throws -> (channel: NativeChannel, toneMode: Character?) {
        let command = Self.channelReadCommand(for: model)
        return try await withCATTransaction {
            try await sendCommand(String(format: "%@%03d", command, number))
            let reply = try await receiveResponse()
            if reply == "?" { return (NativeChannel(number: number), nil) }  // newcat.c:7984
            let channel = try Self.parseChannel(reply, number: number)
            let c = Array(reply)
            return (channel, c[22 + (["+", "-"].contains(c[13]) ? 0 : 1)])
        }
    }

    /// `MT` where `newcat_get_channel` uses it (newcat.c:7963), else `MR`.
    static func channelReadCommand(for model: YaesuReceiverSettingsModel) -> String {
        [.ft991, .ft991a, .ft710, .ftdx101d, .ftdx101mp].contains(model) ? "MT" : "MR"
    }

    /// Hamlib's `common_ctcss_list` (tones.h:55), tenths of a hertz.
    static let commonCTCSS: [Int] = [
        670, 693, 719, 744, 770, 797, 825, 854, 885, 915, 948, 974, 1000, 1035, 1072, 1109, 1148, 1188, 1230, 1273,
        1318, 1365, 1413, 1462, 1514, 1567, 1598, 1622, 1655, 1679, 1713, 1738, 1773, 1799, 1835, 1862, 1899, 1928,
        1966, 1995, 2035, 2065, 2107, 2181, 2257, 2291, 2336, 2418, 2503, 2541,
    ]

    /// Hamlib's `newcat_mode_conv` (newcat.c:11115) as `rig_strrmode` names.
    static let channelModeNames: [Character: String] = [
        "1": "LSB", "2": "USB", "3": "CW", "4": "FM", "5": "AM", "6": "RTTY", "7": "CWR", "8": "PKTLSB",
        "9": "RTTYR", "A": "PKTFM", "B": "FMN", "C": "PKTUSB", "D": "AMN", "E": "C4FM", "F": "PKTFMN",
    ]

    static func parseChannel(_ reply: String, number: Int) throws -> NativeChannel {
        let c = Array(reply)
        guard c.count >= 27, c[0] == "M", ["R", "T"].contains(c[1]) else { throw RigError.invalidResponse }
        let o = ["+", "-"].contains(c[13]) ? 0 : 1
        guard c.count >= 26 + o, let frequency = Double(String(c[5..<13 + o])),
              let clarifier = Int(String(c[13 + o..<18 + o]).replacingOccurrences(of: "+", with: "")) else {
            throw RigError.invalidResponse
        }
        var channel = NativeChannel(number: number, frequency: frequency)
        channel.shift = ["1": "+", "2": "-"][c[25 + o]] ?? "None"
        let toneIndex = Int(String(c[23 + o..<25 + o])) ?? 0
        let tone = toneIndex < commonCTCSS.count ? commonCTCSS[toneIndex] : 0
        if c[22 + o] == "1" { channel.ctcssSquelch = tone } else if c[22 + o] == "2" { channel.ctcssTone = tone }
        channel.isMemory = c[21 + o] == "1"
        channel.mode = channelModeNames[c[20 + o]] ?? "LSB"  // newcat.c:8058
        if c[18 + o] == "1" { channel.rit = clarifier } else if c[19 + o] == "1" { channel.xit = clarifier }
        return channel
    }
}
