import Foundation

// MARK: - FTX-1 native channel write (ftx1_set_channel, ftx1/ftx1_mem.c:192)
//
// The FTX-1's `MW` command is broken in firmware (issue #2034), so Hamlib programs
// VFO B and commits it with `BM`:
//
//   MC1<ch:5>;  point the Sub-side cursor at the slot (ignored if rejected)
//   VM000;      force VFO mode
//   FB<hz:9>;   MD1<mode>;   (a failure here skips to the restore)
//   FM-family channels only: CT/CN for DCS or CTCSS (CT1<1|2> then CN10<tone>; CT10 when none),
//     then OS1<0|1|2> for the shift
//   clarifier: `CF100<0|1>0000;` `CF100<2|3>0000;` `CF101<sign><4 digits>;`, or both cleared
//   BM;
//   restore: clarifier and (FM) CT cleared, VFO B's frequency and mode replayed from the
//   `FB;` and `MD1;` read at entry
//
// DCS is never in the FTX-1's chan_list caps, so `dcs_code` stays 0 here. The restore
// runs on every path and its failures are ignored, as in Hamlib. DCS and the TX
// clarifier flag do not survive `BM` (documented in ftx1_mem.c:176). Hamlib clears
// its memory-mode flag at the end; there is no such flag here.

extension YaesuCATProtocol: SupportsNativeChannelWrite {

    /// Writes a channel through the radio's own Hamlib `set_channel` routine (see ``SupportsNativeChannelWrite``).
    public func writeNativeChannel(_ channel: NativeChannel) async throws {
        guard quirks.usesFTX1PowerCommands else {
            try await writeNewcatChannel(channel)
            return
        }
        guard (1...117).contains(channel.number) else {
            throw RigError.invalidParameter("FTX-1 memory channel must be 1...117")
        }
        guard let modeCharacter = Self.ftx1ChannelModes.first(where: { $0.value == channel.mode })?.key else {
            throw RigError.invalidParameter("FTX-1 cannot store mode \(channel.mode)")  // ftx1_mem.c:229
        }
        let isFM = ["FM", "FMN", "PKTFM"].contains(channel.mode)

        try await withCATTransaction {
            var savedFrequency: String?
            var savedMode: String?
            if (try? await sendCommand("FB")) != nil, let reply = try? await receiveResponse() { savedFrequency = reply }
            if (try? await sendCommand("MD1")) != nil, let reply = try? await receiveResponse() { savedMode = reply }

            try? await sendSetCommand(String(format: "MC1%05d", channel.number))
            try? await sendSetCommand("VM000")
            var failure: Error?
            do {
                try await sendSetCommand(String(format: "FB%09.0f", channel.frequency))
                try await sendSetCommand("MD1\(modeCharacter)")
                if isFM { await programFTX1Tone(channel) }
                await programFTX1Clarifier(channel)
                try await sendSetCommand("BM")
            } catch {
                failure = error
            }

            try? await sendSetCommand("CF10000000")
            try? await sendSetCommand("CF10020000")
            if isFM { try? await sendSetCommand("CT10") }
            if let savedFrequency { try? await sendSetCommand(savedFrequency) }
            if let savedMode { try? await sendSetCommand(savedMode) }
            if let failure { throw failure }
        }
    }

    /// ftx1_mem.c:284-335. Every command's failure is ignored.
    private func programFTX1Tone(_ channel: NativeChannel) async {
        if channel.dcsCode != 0 {
            try? await sendSetCommand("CT13")
            try? await sendSetCommand(String(format: "CN11%03d", channel.dcsCode))
        } else if channel.ctcssTone != 0 {
            try? await sendSetCommand("CT1" + (channel.ctcssSquelch != 0 ? "2" : "1"))
            if let index = Self.commonCTCSS.firstIndex(of: channel.ctcssTone) {
                try? await sendSetCommand(String(format: "CN10%03d", index))
            }
        } else {
            try? await sendSetCommand("CT10")
        }
        try? await sendSetCommand("OS1" + (channel.shift == "+" ? "1" : channel.shift == "-" ? "2" : "0"))
    }

    /// ftx1_mem.c:337-384: one shared offset, RIT's wins when both are set.
    private func programFTX1Clarifier(_ channel: NativeChannel) async {
        guard channel.rit != 0 || channel.xit != 0 else {
            try? await sendSetCommand("CF10000000")
            try? await sendSetCommand("CF10020000")
            return
        }
        let offset = channel.rit != 0 ? channel.rit : channel.xit
        let sign = offset >= 0 ? "+" : "-"
        try? await sendSetCommand("CF100\(channel.rit != 0 ? 1 : 0)0000")
        try? await sendSetCommand("CF100\(channel.xit != 0 ? 3 : 2)0000")
        try? await sendSetCommand(String(format: "CF101%@%04d", sign, min(abs(offset), 9999)))
    }
}
