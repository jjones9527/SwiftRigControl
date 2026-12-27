import Foundation

// MARK: - FTX-1 native channel read (ftx1_get_channel, ftx1/ftx1_mem.c:544)
//
// `MR<5-digit channel>;` answers (after "MR" and the echoed channel):
//
//   0-8 frequency, 9 clarifier sign, 10-13 clarifier, 14 RX clarifier flag,
//   15 TX clarifier flag, 16 mode, 17 VFO/memory (skipped), 18 tone mode
//   (1 squelch, 2 encode, 3 DCS; the firmware's MW/MR encoding, which is
//   swapped relative to CT), 19-20 reserved, 21 shift.
//
// The reply carries the tone mode but not the tone, so Hamlib selects the
// channel with `MC`, reads `CN00` (CTCSS) or `CN01` (DCS) and then puts the
// radio back (ftx1_mem.c:449-519). That is as intrusive here as there: the
// front panel briefly shows the channel. A failed `MR` is an error (unlike
// newcat_get_channel, which treats `?;` as an empty channel); Hamlib's
// ftx1_get_channel returns the command's status. We follow it. Width stays 0
// (RIG_PASSBAND_NORMAL) and `read_only` is ignored, as in ftx1_get_channel.
//
// DCS (tone mode 3) reads `CN01` into `dcsCode` (ftx1_mem.c:478-486 at
// `ba5c3640c`). Hamlib stores the reply's three-digit field as it stands,
// which is the code *number* (000-103), not the code: `ftx1_get_dcs_code`
// maps the same field through `ftx1_dcs_num_to_code` (ftx1_ctcss.c:345), and
// `ftx1_set_channel` writes `dcs_code` back raw as `CN11%03u`
// (ftx1_mem.c:288-296; ported in YaesuCATProtocol+FTX1ChannelWrite). Followed
// as Hamlib does it, so `h` prints what rigctl prints and a read round-trips
// through the native write. The FTX-1 has no `MemoryChannel` content access
// (YaesuCATProtocol+MemoryChannels), so no caller sees the number as a code.

extension YaesuCATProtocol {

    /// `ftx1_get_channel`.
    func readFTX1Channel(_ number: Int) async throws -> NativeChannel {
        guard (1...117).contains(number) else {
            throw RigError.invalidParameter("FTX-1 memory channel must be 1...117")
        }
        return try await withCATTransaction {
            try await sendCommand(String(format: "MR%05d", number))
            let reply = try await receiveResponse()
            var channel = try Self.parseFTX1Channel(reply, number: number)
            if let toneMode = Self.ftx1ToneMode(reply), (1...3).contains(toneMode) {
                await readFTX1ChannelTone(number, toneMode: toneMode, into: &channel)
            }
            return channel
        }
    }

    /// `rig_strrmode` names for the FTX-1 mode digit (ftx1_mem.c:631); anything else is USB.
    static let ftx1ChannelModes: [Character: String] = [
        "1": "LSB", "2": "USB", "3": "CW", "4": "FM", "5": "AM", "6": "RTTYR", "7": "CWR", "8": "PKTLSB",
        "9": "RTTY", "A": "PKTFM", "B": "FMN", "C": "PKTUSB", "D": "AMN", "E": "PSK",
    ]

    static func ftx1ToneMode(_ reply: String) -> Int? {
        let c = Array(reply)
        guard c.count >= 29 else { return nil }
        return Int(String(c[25]))
    }

    static func parseFTX1Channel(_ reply: String, number: Int) throws -> NativeChannel {
        let c = Array(reply)
        guard c.count >= 29, c[0] == "M", c[1] == "R",  // ftx1_mem.c:582
              let frequency = Double(String(c[7..<16])),
              let offset = Int(String(c[17..<21])) else { throw RigError.invalidResponse }
        var channel = NativeChannel(number: number, frequency: frequency)
        channel.isMemory = true  // rigctl's `h <n>` asks for RIG_VFO_MEM; the backend leaves it
        let clarifier = c[16] == "-" ? -offset : offset
        if c[21] == "1" { channel.rit = clarifier }
        if c[22] == "1" { channel.xit = clarifier }
        channel.mode = ftx1ChannelModes[c[23]] ?? "USB"
        channel.shift = ["1": "+", "2": "-"][c[28]] ?? "None"
        return channel
    }

    /// `ftx1_read_channel_tone_state` (ftx1_mem.c:449): select the channel, read
    /// `CN01` (DCS) or `CN00` (CTCSS), restore VFO or memory mode. Best effort,
    /// like Hamlib's.
    private func readFTX1ChannelTone(_ number: Int, toneMode: Int, into channel: inout NativeChannel) async {
        var savedMode: String?
        var savedChannel: String?
        if (try? await sendCommand("VM0")) != nil, let reply = try? await receiveResponse() { savedMode = reply }
        if (try? await sendCommand("MC0")) != nil, let reply = try? await receiveResponse() { savedChannel = reply }

        if (try? await sendSetCommand(String(format: "MC%06d", number))) != nil {
            if toneMode == 3 {
                // Main-side DCS number, stored raw (see the top of this file).
                if (try? await sendCommand("CN01")) != nil, let reply = try? await receiveResponse(),
                   let value = Self.ftx1ToneIndex(reply) {
                    channel.dcsCode = value
                }
            } else if (try? await sendCommand("CN00")) != nil, let reply = try? await receiveResponse(),
               let index = Self.ftx1ToneIndex(reply), index < Self.commonCTCSS.count {
                let tone = Self.commonCTCSS[index]
                channel.ctcssTone = tone
                if toneMode == 1 { channel.ctcssSquelch = tone }  // TSQ: encode and decode (ftx1_mem.c:499)
            }
        }

        if savedMode == "VM011", let savedChannel {
            try? await sendSetCommand(savedChannel)
        } else {
            try? await sendSetCommand("VM000")
        }
    }

    /// `%2d%3d` after "CN": the second group is the tone number.
    static func ftx1ToneIndex(_ reply: String) -> Int? {
        guard reply.hasPrefix("CN"), reply.count >= 7 else { return nil }
        return Int(String(reply.dropFirst(4).prefix(3)))
    }
}
