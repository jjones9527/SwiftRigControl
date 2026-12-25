import Foundation

// MARK: - Native channel write (ic746pro_set_channel, ic746.c:1095)
//
// `1A 00 <channel, 2 bytes big-endian BCD> <44-byte record>` with the record laid out
// exactly as `IcomCIVProtocol+ChannelRead.swift` reads it (`mem_buf_t`, ic746.c:110):
// flags (0x10 split, else 0x01 skip), then for the receive and transmit sides
// frequency (little-endian BCD), mode, filter, data, duplex, tone, tone squelch and DCS code,
// then the 9-character name. The reply must be a single ACK.
//
// - An empty write (frequency 0 and no mode) erases instead: `08 <ch>` selects the channel
//   and `0B` clears it, each ACKed.
// - The mode and the transmit mode both go through `rig2icom_mode`, so a transmit mode
//   that is not a mode (the body's "None") is RPRT -1 even without a split; so is any
//   mode the table lacks. The filter byte is Wide (1), Medium (2) or Narrow (3) by comparing
//   the width with the radio's normal passband (0 means the radio's default, written as
//   Medium).
// - Tones are written as tenths of a hertz in 3 bytes big-endian BCD, 88.5 Hz when unset
//   ("not empty otherwise the call fail"), and DCS code 023 when unset. The duplex byte is
//   `rptr_shift` as the raw enum (none 0, minus 1, plus 2), as in Hamlib, not the 0x10/0x20
//   the layout comment describes. The same tones, duplex and data flag go to both sides.
// - The IC-7400 is the same Hamlib model as the IC-746PRO (`ic746pro_caps`, ic746.c:418
//   at ba5c3640c) and writes the same way.

extension IcomCIVProtocol: SupportsNativeChannelWrite {

    /// Whether this radio has a native `set_channel` routine (see ``SupportsNativeChannelWrite``).
    public var implementsNativeChannelWrite: Bool { Self.ic746proChannelModels.contains(radioModel) || radioModel == .icr75 }

    /// Writes a channel through the radio's own Hamlib `set_channel` routine (see ``SupportsNativeChannelWrite``).
    public func writeNativeChannel(_ channel: NativeChannel) async throws {
        if radioModel == .icr75 { return try await writeR75Channel(channel) }
        guard Self.ic746proChannelModels.contains(radioModel) else {
            throw RigError.unsupportedOperation("Channel writes are not implemented for \(radioModel.rawValue)")
        }
        guard (0...9999).contains(channel.number) else { throw RigError.invalidParameter("Channel must be 0...9999") }
        let channelBCD = Self.encodeBCD(channel.number, digits: 4)

        if channel.frequency == 0 && channel.mode.isEmpty {
            try await withCATTransaction {
                try await acknowledged(command: [0x08], data: channelBCD)
                try await acknowledged(command: [0x0B], data: [])
            }
            return
        }

        let (mode, filter) = try Self.ic746CodeAndFilter(channel.mode, width: channel.width)
        let (txMode, txFilter) = try Self.ic746CodeAndFilter(channel.txMode, width: channel.txWidth)
        let shift: UInt8 = channel.shift == "+" ? 2 : channel.shift == "-" ? 1 : 0
        let data: UInt8 = channel.dataFlag ? 1 : 0
        let tone = Self.encodeBCD(channel.ctcssTone == 0 ? 885 : channel.ctcssTone, digits: 6)
        let squelch = Self.encodeBCD(channel.ctcssSquelch == 0 ? 885 : channel.ctcssSquelch, digits: 6)
        let dcs = Self.encodeBCD(channel.dcsCode == 0 ? 23 : channel.dcsCode, digits: 4)

        func side(frequency: Double, mode: UInt8, filter: UInt8) -> [UInt8] {
            Array(Self.encodeBCD(Int(frequency), digits: 10).reversed()) + [mode, filter, data, shift] + tone + squelch + dcs
        }
        var name = Array(channel.name.utf8.prefix(9))
        name += [UInt8](repeating: 0, count: 9 - name.count)  // memcpy of a zero-padded channel_desc
        let flags: UInt8 = channel.split ? 0x10 : (channel.skip ? 0x01 : 0)
        let record = [flags] + side(frequency: channel.frequency, mode: mode, filter: filter)
            + side(frequency: channel.txFrequency, mode: txMode, filter: txFilter) + name

        try await withCATTransaction {
            try await acknowledged(command: [0x1A], data: [0x00] + channelBCD + record)
        }
    }

    private func acknowledged(command: [UInt8], data: [UInt8]) async throws {
        try await sendFrame(CIVFrame(to: civAddress, command: command, data: data))
        let response = try await receiveFrame()
        guard response.isAck else { throw RigError.commandFailed("Radio rejected the channel write") }  // ic746.c:1232
    }

    /// `rig2icom_mode` (frame.c:769) for this radio: the mode byte and the filter byte.
    static func ic746CodeAndFilter(_ mode: String, width: Int, filters: [(modes: Set<String>, width: Int)] = ic746proFilters,
                                   defaultFilter: UInt8? = 0x02) throws -> (UInt8, UInt8) {
        let codes: [String: UInt8] = [
            "LSB": 0x00, "PKTLSB": 0x00, "USB": 0x01, "PKTUSB": 0x01, "AM": 0x02, "PKTAM": 0x02, "AMN": 0x02,
            "AMS": 0x11, "CW": 0x03, "CWR": 0x07, "RTTY": 0x04, "RTTYR": 0x08, "PSK": 0x12, "PSKR": 0x13,
            "FM": 0x05, "PKTFM": 0x05, "FMN": 0x05, "PKTFMN": 0x05, "WFM": 0x06,
        ]
        guard let code = codes[mode] else { throw RigError.invalidParameter("Unsupported mode '\(mode)'") }  // frame.c:867
        let folded = mode == "CWR" ? "CW" : mode == "RTTYR" ? "RTTY" : mode
        let medium = filters.first { $0.modes.contains(folded) }?.width ?? 0
        let filter: UInt8
        if width == 0 { filter = defaultFilter ?? 0xFF }  // the IC-746PRO writes PD_MEDIUM_3 (ic746.c:1136); the IC-R75 leaves -1
        else if width < medium { filter = 0x03 }
        else if width == medium { filter = 0x02 }
        else { filter = 0x01 }
        return (code, filter)
    }
}
