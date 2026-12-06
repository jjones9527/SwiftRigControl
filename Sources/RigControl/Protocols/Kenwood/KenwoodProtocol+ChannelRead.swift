import Foundation

// MARK: - Native channel read (kenwood_get_channel, ts2000_get_channel)
//
// Two Hamlib routines cover the Kenwood HF radios whose backend has its own
// `get_channel` (kenwood.c:6559 and ts2000.c:1247, upstream `bdd8272`):
//
// `kenwood_get_channel` (TS-450S, TS-570D/S, TS-690S, TS-850S, TS-940S), `MR0<bank><cc>;`
// with bank a space, or `0` on the TS-940S. Reply, after the two-letter prefix:
//   2 receiver, 3 bank, 4-5 channel, 6-16 frequency, 17 mode, 18 lockout,
//   19 tone flag, 20-21 tone number (an index into `kenwood38_ctcss_list`; the
//   TS-450S, TS-690S and TS-940S have no list and read 0).
// `MR1...` then reads the transmit side; equal frequencies mean no split.
//
// `ts2000_get_channel` (TS-2000, TX-500; identical code in tx500.c:373), `MR0<bbcc>`:
//   2 side, 3-5 bank and channel, 6-16 frequency, 17 mode, 18 lockout, 19 tone type
//   (1 tone, 2 CTCSS, 3 DCS), 20-21 tone, 22-23 CTCSS, 24-26 DCS, 27 reverse,
//   28 shift, 29-37 offset, 38-39 step, 40 group, 41... name.
//   CTCSS numbers start at 1; DCS numbers at 0.
//
// A frequency of 0 is `RIG_ENAVAIL` (empty channel) in both. `read_only = 0` is
// `RIG_ENIMPL` after the read; here it is refused before any I/O. The TS-2000
// routine rejects a VFO target (`chan->vfo != RIG_VFO_MEM`, RPRT -1); the
// generic one reads channel 0 and leaves the VFO name `VFO`. Hamlib indexes its
// tone lists with `atoi` and no bounds check; an index outside a list reads 0 here.

extension KenwoodProtocol: SupportsNativeChannelRead {

    public func readNativeChannel(_ number: Int, isMemory: Bool) async throws -> NativeChannel {
        switch receiverSettingsModel {
        case .ts2000?, .tx500?:
            guard isMemory else { throw RigError.invalidParameter("TS-2000 channel reads need a memory channel") }
            return try await readTS2000Channel(number)
        case .ts570d?, .ts570s?, .ts850s?:
            return try await readLegacyChannel(number, tones: Self.kenwood38CTCSS)
        default:
            guard readsMemoryChannelFromIF else {
                throw RigError.unsupportedOperation("Channel reads are not implemented for this radio")
            }
            return try await readLegacyChannel(number, tones: [])
        }
    }

    /// `kenwood38_ctcss_list` (kenwood.c:174), tenths of a hertz.
    static let kenwood38CTCSS: [Int] = [
        670, 719, 744, 770, 797, 825, 854, 885, 915, 948, 974, 1000, 1035, 1072, 1109, 1148, 1188, 1230, 1273, 1318,
        1365, 1413, 1462, 1514, 1567, 1622, 1679, 1738, 1799, 1862, 1928, 2035, 2107, 2181, 2257, 2336, 2418, 2503,
    ]

    /// `ts2000_ctcss_list` (ts2000.c:94 and tx500.c:66): the 38 tones plus 1750 Hz.
    static let ts2000CTCSS: [Int] = kenwood38CTCSS + [17500]

    /// `ts2000_dcs_list` (ts2000.c:106).
    static let ts2000DCS: [Int] = [
        23, 25, 26, 31, 32, 36, 43, 47, 51, 53, 54, 65, 71, 72, 73, 74, 114, 115, 116, 122, 125, 131, 132, 134, 143,
        145, 152, 155, 156, 162, 165, 172, 174, 205, 212, 223, 225, 226, 243, 244, 245, 246, 251, 252, 255, 261, 263,
        265, 266, 271, 274, 306, 311, 315, 325, 331, 332, 343, 346, 351, 356, 364, 365, 371, 411, 412, 413, 423, 431,
        432, 445, 446, 452, 454, 455, 462, 464, 465, 466, 503, 506, 516, 523, 526, 532, 546, 565, 606, 612, 624, 627,
        631, 632, 654, 662, 664, 703, 712, 723, 731, 732, 734, 743, 754,
    ]

    /// `kenwood_mode_table` (kenwood.c:143) as `rig_strrmode` names; "" is `RIG_MODE_NONE`.
    static let kenwoodChannelModes: [String] = [
        "", "LSB", "USB", "CW", "FM", "AM", "RTTY", "CWR", "", "RTTYR", "PSK", "PSKR", "PKTLSB", "PKTUSB", "PKTFM",
        "PKTAM", "LSBD2", "USBD2", "", "", "LSBD3", "USBD3", "", "",
    ]

    /// `ts940_mode_table` (ts940.c:49).
    static let ts940ChannelModes: [String] = ["", "LSB", "USB", "CW", "FM", "AM"]

    private func channelMode(_ character: Character) -> String {
        let table = usesTS940Channels ? Self.ts940ChannelModes : Self.kenwoodChannelModes
        guard let digit = character.wholeNumberValue, digit < table.count else { return "" }
        return table[digit]
    }

    // MARK: kenwood_get_channel

    private func readLegacyChannel(_ number: Int, tones: [Int]) async throws -> NativeChannel {
        let bank = usesTS940Channels ? "0" : " "
        return try await withCATTransaction {
            try await sendCommand(String(format: "MR0%@%02d", bank, number))
            let c = Array(try await receiveResponse())
            guard c.count >= 22, c[0] == "M", c[1] == "R",
                  let frequency = Int(String(c[6..<17])), let channelNumber = Int(String(c[4..<6])) else {
                throw RigError.invalidResponse
            }
            var channel = NativeChannel(number: channelNumber, isMemory: false, frequency: Double(frequency))
            channel.vfoName = "VFO"  // kenwood.c:6603
            if c[19] != "0", c[19] != " ", !tones.isEmpty, let index = Int(String(c[20..<22])), index < tones.count {
                channel.ctcssTone = tones[index]
            }
            channel.mode = channelMode(c[17])
            if frequency == 0 { throw RigError.unsupportedOperation("Channel \(number) is empty") }  // RIG_ENAVAIL
            try await readTransmitSide(&channel, command: String(format: "MR1%@%02d", bank, number), minimum: 22)
            return channel
        }
    }

    /// The `MR1` read both routines use to find a split (kenwood.c:6639, ts2000.c:1453).
    private func readTransmitSide(_ channel: inout NativeChannel, command: String, minimum: Int) async throws {
        try await sendCommand(command)
        let c = Array(try await receiveResponse())
        guard c.count >= minimum, let frequency = Int(String(c[6..<17])) else { throw RigError.invalidResponse }
        if Double(frequency) == channel.frequency {
            channel.split = false
        } else {
            channel.split = true
            channel.txFrequency = Double(frequency)
            channel.txMode = channelMode(c[17])
        }
    }

    // MARK: ts2000_get_channel

    private func readTS2000Channel(_ number: Int) async throws -> NativeChannel {
        try await withCATTransaction {
            try await sendCommand(String(format: "MR0%03d", number))
            let c = Array(try await receiveResponse())
            guard c.count >= 41, c[0] == "M", c[1] == "R",
                  let frequency = Int(String(c[6..<17])), let channelNumber = Int(String(c[3..<6])),
                  let offset = Int(String(c[29..<38])) else { throw RigError.invalidResponse }
            func digits(_ range: Range<Int>) -> Int { Int(String(c[range])) ?? 0 }
            func tone(_ list: [Int], _ index: Int) -> Int { list.indices.contains(index) ? list[index] : 0 }

            var channel = NativeChannel(number: channelNumber, isMemory: true, frequency: Double(frequency))
            if c.count > 41 { channel.name = String(c[41...]) }
            channel.offset = offset
            channel.shift = ["1": "+", "2": "-"][c[28]] ?? "None"
            if c[27] == "1" { channel.functions.append("REV") }
            switch c[19] {
            case "3":
                channel.dcsCode = tone(Self.ts2000DCS, digits(24..<27))
                channel.dcsSquelch = channel.dcsCode
            case "2":
                channel.functions.append("TSQL")
                channel.ctcssSquelch = tone(Self.ts2000CTCSS, digits(22..<24) - 1)
            case "1":
                channel.functions.append("TONE")
                channel.ctcssTone = tone(Self.ts2000CTCSS, digits(20..<22) - 1)
            default: break
            }
            channel.mode = channelMode(c[17])
            let step = digits(38..<40)
            if channel.mode == "AM" || channel.mode == "FM" {
                let steps = [5000, 6250, 10000, 12500, 15000, 20000, 25000, 30000, 50000, 100_000]
                channel.tuningStep = steps.indices.contains(step) ? steps[step] : 0
            } else {
                let steps = [1000, 2500, 5000, 10000]
                channel.tuningStep = steps.indices.contains(step) ? steps[step] : 0
            }
            if frequency == 0 { throw RigError.unsupportedOperation("Channel \(number) is empty") }  // RIG_ENAVAIL
            try await readTransmitSide(&channel, command: String(format: "MR1%03d", number), minimum: 18)
            return channel
        }
    }
}
