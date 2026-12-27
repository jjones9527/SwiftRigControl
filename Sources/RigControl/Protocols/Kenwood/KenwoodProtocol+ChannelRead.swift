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
// `ts2000_get_channel` (TS-2000, TX-500; identical code in tx500.c:373 and `pihspdr_get_channel`, pihpsdr.c:358,
// which differs only in using `common_ctcss_list` and `common_dcs_list`), `MR0<bbcc>`:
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

    /// Reads a channel through the radio's own Hamlib `get_channel` routine (see ``SupportsNativeChannelRead``).
    public func readNativeChannel(_ number: Int, isMemory: Bool) async throws -> NativeChannel {
        if !isMemory, [.ts2000, .tx500, .pihpsdr].contains(receiverSettingsModel) {
            throw RigError.invalidParameter("TS-2000 channel reads need a memory channel")
        }
        guard let channel = try await readChannelContents(number) else {
            throw RigError.unsupportedOperation("Channel \(number) is empty")  // RIG_ENAVAIL
        }
        return channel
    }

    /// The model's `get_channel` routine, nil for an empty channel (Hamlib's `RIG_ENAVAIL`).
    ///
    /// - Parameters:
    ///   - number: The channel number.
    ///   - legacyToneBase: The number of the first tone in the TS-570D/S and
    ///     TS-850S record: 0 as `kenwood_get_channel` reads it (the rigctld
    ///     bridge), 1 as the radios number it (the memory API; see
    ///     `KenwoodProtocol+MemoryChannels.swift`).
    func readChannelContents(_ number: Int, legacyToneBase: Int = 0) async throws -> NativeChannel? {
        switch receiverSettingsModel {
        case .ts2000?, .tx500?, .pihpsdr?:
            return try await readTS2000Channel(number)
        case .ts570d?, .ts570s?, .ts850s?:
            return try await readLegacyChannel(number, tones: KenwoodChannelTables.kenwood38CTCSS, base: legacyToneBase)
        default:
            guard readsMemoryChannelFromIF else {
                throw RigError.unsupportedOperation("Channel reads are not implemented for this radio")
            }
            return try await readLegacyChannel(number, tones: [])
        }
    }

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

    private func readLegacyChannel(_ number: Int, tones: [Int], base: Int = 0) async throws -> NativeChannel? {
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
            if c[19] != "0", c[19] != " ", !tones.isEmpty, let number = Int(String(c[20..<22])),
               tones.indices.contains(number - base) {
                channel.ctcssTone = tones[number - base]
            }
            channel.skip = c[18] == "1"  // memory lockout, kenwood.c:6635-6639 at ba5c3640c
            channel.mode = channelMode(c[17])
            if frequency == 0 { return nil }  // RIG_ENAVAIL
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

    private func readTS2000Channel(_ number: Int) async throws -> NativeChannel? {
        try await withCATTransaction {
            try await sendCommand(String(format: "MR0%03d", number))
            let c = Array(try await receiveResponse())
            guard c.count >= 41, c[0] == "M", c[1] == "R",
                  let frequency = Int(String(c[6..<17])), let channelNumber = Int(String(c[3..<6])),
                  let offset = Int(String(c[29..<38])) else { throw RigError.invalidResponse }
            func digits(_ range: Range<Int>) -> Int { Int(String(c[range])) ?? 0 }
            func tone(_ list: [Int], _ index: Int) -> Int { list.indices.contains(index) ? list[index] : 0 }
            let ctcssList = receiverSettingsModel == .pihpsdr ? YaesuCATProtocol.commonCTCSS : KenwoodChannelTables.ts2000CTCSS

            var channel = NativeChannel(number: channelNumber, isMemory: true, frequency: Double(frequency))
            if c.count > 41 { channel.name = String(c[41...]) }
            channel.offset = offset
            channel.shift = ["1": "+", "2": "-"][c[28]] ?? "None"
            if c[27] == "1" { channel.functions.append("REV") }
            switch c[19] {
            case "3":
                channel.dcsCode = tone(KenwoodChannelTables.commonDCS, digits(24..<27))
                channel.dcsSquelch = channel.dcsCode
            case "2":
                channel.functions.append("TSQL")
                channel.ctcssSquelch = tone(ctcssList, digits(22..<24) - 1)
            case "1":
                channel.functions.append("TONE")
                channel.ctcssTone = tone(ctcssList, digits(20..<22) - 1)
            default: break
            }
            channel.skip = c[18] == "1"  // memory lockout, ts2000.c:1381-1385 at ba5c3640c
            channel.mode = channelMode(c[17])
            let step = digits(38..<40)
            if channel.mode == "AM" || channel.mode == "FM" {
                let steps = [5000, 6250, 10000, 12500, 15000, 20000, 25000, 30000, 50000, 100_000]
                channel.tuningStep = steps.indices.contains(step) ? steps[step] : 0
            } else {
                let steps = [1000, 2500, 5000, 10000]
                channel.tuningStep = steps.indices.contains(step) ? steps[step] : 0
            }
            if frequency == 0 { return nil }  // RIG_ENAVAIL
            try await readTransmitSide(&channel, command: String(format: "MR1%03d", number), minimum: 18)
            return channel
        }
    }
}
