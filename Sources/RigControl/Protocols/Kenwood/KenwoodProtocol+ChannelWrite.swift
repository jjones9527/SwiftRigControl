import Foundation

// MARK: - Native channel write (kenwood_set_channel, ts570_set_channel, ts2000_set_channel)
//
// Three Hamlib routines cover the Kenwood HF radios whose backend has its own
// `set_channel` (upstream `bdd8272`). Each writes the receive side with `MW0…`
// and then the transmit side with `MW1…`.
//
// `kenwood_set_channel` (kenwood.c:6681; TS-450S, TS-690S, TS-940S):
//   `MW0<bank><cc:2><freq:11><mode><skip><tone flag><tone:2> ` (a trailing space),
//   bank a space, or `0` + bank number on the TS-940S. The mode is the index in the
//   radio's mode table (an unknown mode is RPRT -1), the tone is its index in the
//   radio's CTCSS list plus 1. The TS-450S, TS-690S and TS-940S have no list, which
//   makes Hamlib dereference NULL when a tone is set; that is refused here (RPRT -1).
//   `MW1…` carries the transmit frequency and mode, or zeros without a split.
//
// `ts570_set_channel` (ts570.c:686; TS-570D/S) and `ts850_set_channel` (ts850.c:507; TS-850S),
// identical: `MW0 <cc:2><freq:11><mode>0<tone flag><tone:2> `. The mode is the local
// `mode_to_char`, whose answer for an unsupported mode is NUL, and the transmit mode
// is NUL without a split: C then ends the command string at that byte, so the frame
// is cut short exactly there (and the radio will most likely reject it). The tone is
// the 1-based position in `kenwood38_ctcss_list`, 39 when absent from it.
//
// `ts2000_set_channel` (ts2000.c:1485, tx500.c:611, pihpsdr.c:596; TS-2000, TX-500, PiHPSDR):
//   `MW0<ccc><freq:11><mode><skip><sqltype><tone:2><ctcss:2><dcs:3><rev><shift><offset:9>0<step><group><name>;`
//   sqltype is 1 tone, 2 CTCSS squelch, 3 DCS (the last one set wins). CTCSS numbers
//   are written 1-based (0 when not in the list), DCS numbers 0-based. With a split,
//   `MW1…` repeats the frame with the transmit frequency and mode, the DCS number
//   plus 1 (Hamlib's off-by-one, kept) and a trailing `;\n` that Hamlib's transaction
//   follows with another `;`.
// The skip flag is bit 0 of the body's FLAG field. The tuning step is coded by the table
// for AM and FM, else the 4-entry SSB table; anything else is 0.

extension KenwoodProtocol: SupportsNativeChannelWrite {

    /// Writes a channel through the radio's own Hamlib `set_channel` routine (see ``SupportsNativeChannelWrite``).
    public func writeNativeChannel(_ channel: NativeChannel) async throws {
        switch receiverSettingsModel {
        case .ts2000?, .tx500?, .pihpsdr?:
            try await writeTS2000Channel(channel)
        case .ts570d?, .ts570s?, .ts850s?:
            try await writeLegacyTS570Channel(channel)
        default:
            guard readsMemoryChannelFromIF else {
                throw RigError.unsupportedOperation("Channel writes are not implemented for this radio")
            }
            try await writeGenericChannel(channel)
        }
    }

    /// `rmode2kenwood` (kenwood.c:1361): the mode's index in the radio's table, or nil.
    private func modeIndex(_ mode: String) -> Int? {
        guard !mode.isEmpty else { return nil }
        return (usesTS940Channels ? Self.ts940ChannelModes : Self.kenwoodChannelModes).firstIndex(of: mode)
    }

    private func modeCharacter(_ index: Int) -> String {
        String(UnicodeScalar(UInt8(48 + index)))
    }

    // MARK: kenwood_set_channel

    private func writeGenericChannel(_ channel: NativeChannel) async throws {
        guard let mode = modeIndex(channel.mode) else {
            throw RigError.invalidParameter("Unsupported mode '\(channel.mode)'")  // kenwood.c:6694
        }
        var txMode = 0
        if channel.split {
            guard let index = modeIndex(channel.txMode) else {
                throw RigError.invalidParameter("Unsupported mode '\(channel.txMode)'")  // kenwood.c:6703
            }
            txMode = index
        }
        guard channel.ctcssTone == 0 else {
            throw RigError.invalidParameter("This radio has no CTCSS list")  // Hamlib would read a NULL list
        }
        let bank = usesTS940Channels ? String(UnicodeScalar(UInt8(48 + channel.bank))) : " "
        let skip = channel.skip ? "1" : "0"
        let receive = String(format: "MW0%@%02d%011d", bank, channel.number, Int(channel.frequency))
            + modeCharacter(mode) + skip + "0" + "00 "
        let transmit = String(format: "MW1%@%02d%011d", bank, channel.number, channel.split ? Int(channel.txFrequency) : 0)
            + (channel.split ? modeCharacter(txMode) : "0") + skip + "0" + "00 "
        try await withCATTransaction {
            try await sendSetCommand(receive)
            try await sendSetCommand(transmit)
        }
    }

    // MARK: ts570_set_channel / ts850_set_channel

    /// `mode_to_char` (ts570.c:165): NUL for anything it does not know.
    private func legacyModeCharacter(_ mode: String) -> String {
        ["LSB": "1", "USB": "2", "CW": "3", "FM": "4", "AM": "5", "RTTY": "6", "CWR": "7", "RTTYR": "9"][mode] ?? "\0"
    }

    private func writeLegacyTS570Channel(_ channel: NativeChannel) async throws {
        let list = KenwoodChannelTables.kenwood38CTCSS
        var tone = 1
        while tone <= list.count && tone < 39 && list[tone - 1] != channel.ctcssTone { tone += 1 }
        let hasTone = channel.ctcssTone != 0
        if !hasTone { tone = 0 }
        let toneFields = (hasTone ? "1" : "0") + String(format: "%02d", tone) + " "
        let receiveMode = legacyModeCharacter(channel.mode)
        let transmitMode = channel.split ? legacyModeCharacter(channel.txMode) : "\0"
        let receive = String(format: "MW0 %02d%011d", channel.number, Int(channel.frequency))
            + receiveMode + "0" + toneFields
        let transmit = String(format: "MW1 %02d%011d", channel.number, channel.split ? Int(channel.txFrequency) : 0)
            + transmitMode + "0" + toneFields
        try await withCATTransaction {
            try await sendSetCommand(Self.cutAtNUL(receive))
            try await sendSetCommand(Self.cutAtNUL(transmit))
        }
    }

    /// C's `snprintf` into a `char[]` that is then used as a string ends at the first NUL.
    private static func cutAtNUL(_ text: String) -> String {
        text.split(separator: "\0", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? text
    }

    // MARK: ts2000_set_channel

    private func writeTS2000Channel(_ channel: NativeChannel) async throws {
        guard let mode = modeIndex(channel.mode) else {
            throw RigError.invalidParameter("Unsupported mode '\(channel.mode)'")  // ts2000.c:1507
        }
        var txMode = 0
        if channel.split {
            guard let index = modeIndex(channel.txMode) else {
                throw RigError.invalidParameter("Unsupported mode '\(channel.txMode)'")  // ts2000.c:1516
            }
            txMode = index
        }
        let ctcssList = receiverSettingsModel == .pihpsdr ? YaesuCATProtocol.commonCTCSS : KenwoodChannelTables.ts2000CTCSS
        var sqlType = "0"
        var tone = -1
        if channel.ctcssTone != 0, let index = ctcssList.firstIndex(of: channel.ctcssTone) { (tone, sqlType) = (index, "1") }
        var code = -1
        if channel.ctcssSquelch != 0, let index = ctcssList.firstIndex(of: channel.ctcssSquelch) { (code, sqlType) = (index, "2") }
        var dcs = 0
        if channel.dcsCode != 0, let index = KenwoodChannelTables.commonDCS.firstIndex(of: channel.dcsCode) { (dcs, sqlType) = (index, "3") }
        let shift = channel.shift == "+" ? "1" : channel.shift == "-" ? "2" : "0"

        let steps: [Int]
        if channel.mode == "AM" || channel.mode == "FM" {
            steps = [6250, 10000, 12500, 15000, 20000, 25000, 30000, 50000, 100_000]  // 1...9
        } else {
            steps = [2500, 5000, 10000]  // 1...3
        }
        let step = steps.firstIndex(of: channel.tuningStep).map { $0 + 1 } ?? 0
        let reverse = channel.functions.contains("REV") ? "1" : "0"
        let skip = channel.skip ? "1" : "0"

        func frame(_ side: String, frequency: Int, mode: Int, dcsNumber: Int, suffix: String) -> String {
            "MW" + side + String(format: "%03d%011u", channel.number, UInt32(truncatingIfNeeded: frequency))
                + modeCharacter(mode) + skip + sqlType
                + String(format: "%02d%02d%03d", tone + 1, code + 1, dcsNumber)
                + reverse + shift + String(format: "%09d", channel.offset) + "0"
                + String(step) + String(UnicodeScalar(UInt8(truncatingIfNeeded: 48 + channel.scanGroup)))
                + channel.name + suffix
        }
        try await withCATTransaction {
            try await sendSetCommand(frame("0", frequency: Int(channel.frequency), mode: mode, dcsNumber: dcs, suffix: ""))
            if channel.split {
                // ts2000.c:1646 writes the DCS number plus 1 here; the trailing "\n" is
                // followed by the terminator the transaction adds.
                try await sendSetCommand(frame("1", frequency: Int(channel.txFrequency), mode: txMode, dcsNumber: dcs + 1, suffix: ";\n"))
            }
        }
    }
}
