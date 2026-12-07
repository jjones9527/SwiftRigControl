import Foundation

// MARK: - Native channel write (newcat_set_channel, newcat.c:7757)
//
// `MW<ch:3><freq:8|9><clarifier:%+.4d><rit><xit><mode><vfo=0><tone mode><tone:2><shift>;`
// on every newcat model (`MW` is valid for all of them, newcat.c:543), then `VM;`
// (newcat_vfomem_toggle) to leave memory mode again.
//
// - The channel must sit in a chan_list row of type MEM or EDGE (the 60 m and
//   read-only rows are not writable); otherwise RIG_ENAVAIL (-11).
// - Hamlib refuses to write from VFO Sub (RIG_ENTARGET) and skips the final `VM;`
//   only when its cached VFO is memory. This library keeps no memory-VFO state, so the
//   `VM;` is always sent, as Hamlib does from VFO A or B.
// - Clarifier: RIT wins when both are set, so a channel never carries both flags.
// - Tone: a squelch tone writes mode `1`, an encode tone mode `2` (tone wins when
//   both are set). The tone is written as its index in `common_ctcss_list`
//   (index 50 and above become 0); a tone that is not in the list is written
//   as its raw tenths of a hertz, which is what `%02u` does in Hamlib.
// - The frequency width follows the radio's own `IF;` reply (27 characters with the
//   terminator, 26 here, is the 8-digit family; anything else is 9), which is how Hamlib sets `width_frequency`
//   (newcat.c:10260). If the probe fails the model default (9) is used.
// - An unknown mode name writes `0`, as `newcat_modechar` does (newcat.c:11149).
// - A `?;` answer to `MW` is a rejection (`question_mark_response_means_rejected`).
// - DCS is not part of the MW frame. Width, split, name and TX fields are ignored.
//
// FTX-1 has its own `ftx1_set_channel`; see `YaesuCATProtocol+FTX1ChannelWrite.swift`.

extension YaesuCATProtocol {

    /// `newcat_set_channel` for the non-FTX-1 models.
    func writeNewcatChannel(_ channel: NativeChannel) async throws {
        guard let model = receiverSettingsModel else {
            throw RigError.unsupportedOperation("Channel writes are not implemented for this radio")
        }
        // newcat.c:7779: only MEM and EDGE rows are writable.
        guard let rows = HamlibChannelManifest.entries["Yaesu " + model.rawValue],
              rows.contains(where: { channel.number >= $0.first && channel.number <= $0.last
                  && ($0.type == "MEM" || $0.type == "EDGE") }) else {
            throw RigError.unsupportedOperation("Channel \(channel.number) is not a writable memory on \(model.rawValue)")
        }

        let clarifier: Int
        let ritFlag: Character
        let xitFlag: Character
        if channel.rit != 0 {
            (clarifier, ritFlag, xitFlag) = (channel.rit, "1", "0")
        } else if channel.xit != 0 {
            (clarifier, ritFlag, xitFlag) = (channel.xit, "0", "1")
        } else {
            (clarifier, ritFlag, xitFlag) = (0, "0", "0")
        }

        let modeCharacter = Self.channelModeNames.first(where: { $0.value == channel.mode })?.key ?? "0"

        let toneMode: Character
        var tone: Int
        if channel.ctcssTone != 0 {
            (toneMode, tone) = ("2", channel.ctcssTone)
        } else if channel.ctcssSquelch != 0 {
            (toneMode, tone) = ("1", channel.ctcssSquelch)
        } else {
            (toneMode, tone) = ("0", 0)
        }
        if let index = Self.commonCTCSS.firstIndex(of: tone) { tone = index > 49 ? 0 : index }

        let shift: Character = channel.shift == "+" ? "1" : channel.shift == "-" ? "2" : "0"

        try await withCATTransaction {
            var digits = quirks.frequencyDigits
            if (try? await sendCommand("IF")) != nil, let reply = try? await receiveResponse() {
                digits = reply.count == 26 ? 8 : 9  // 27 with Hamlib's terminator
            }
            let frame = String(format: "MW%03d%0\(digits)d%+.4d", channel.number, Int(channel.frequency), clarifier)
                + String(ritFlag) + String(xitFlag) + String(modeCharacter) + "0" + String(toneMode)
                + String(format: "%02u", UInt(tone)) + String(shift)
            try await sendSetCommand(frame)
            try await sendSetCommand("VM")  // newcat.c:7917
        }
    }
}
