import Foundation

// MARK: - Native channel read (ic746pro_get_channel, ic746.c:929)
//
// `1A 00 <channel, 2 bytes big-endian BCD>` returns the stored record. Hamlib
// decodes it with `mem_buf_t` (ic746.c:110), which this port copies offset for
// offset, quirks included:
//
//   0 flags (0x10 split, 0x01 scan skip)
//   1-5 RX frequency (little-endian BCD), 6 mode, 7 filter (signed), 8 data, 9 duplex,
//   10-12 CTCSS tone, 13-15 tone squelch (big-endian BCD, tenths of a hertz), 16-17 DCS code,
//   18-22 TX frequency, 23 TX mode, 24 TX filter, ..., 35-43 name (9 characters)
//
// - The struct is 44 bytes but the radio sends 46 (Hamlib requires a 50-byte reply
//   and rejects anything else with RIG_ERJCTED); the real DCS field is three bytes, so
//   Hamlib's TX block and name start two bytes early. Copied as is: with a real radio
//   the TX fields and the name may read shifted. Unverified on hardware.
// - The repeater shift is `dup >> 8` on a byte, i.e. always none.
// - The repeater offset is not in the record; Hamlib reads the default for the band
//   (`1A 05 14` HF, `1A 05 15` 6 m, `1A 05 16` 2 m, three-byte little-endian BCD
//   in units of 100 Hz).
// - A blank channel (`1A 00 <ch> FF`) is RIG_OK with every field empty and a name of
//   nine spaces; the skip flag is set.
// - Width comes from `icom2rig_mode`: filter 1 is the wide passband (or the normal one when
//   the table has none), 2 the normal one when a wide exists else the narrow one,
//   3 the narrow one, from this radio's filter list (ic746.c:523). The VFO of the request
//   is ignored: a VFO target reads channel 0 and prints `VFO: MEM`.
// The IC-7400 is the IC-746PRO sold outside the US and Hamlib has one model for
// both (`ic746pro_caps`, ic746.c:418 at ba5c3640c), so it reads the same way. Through
// wave 3 it was left out on the belief that its backend was missing, and the bridge
// answered `h` with an error. `read_only = 0` is refused before any I/O.

extension IcomCIVProtocol: SupportsNativeChannelRead {

    /// Only the ported model refuses `read_only = 0`; the others fall through to RPRT -11.
    public var refusesWritableChannelRead: Bool { Self.ic746proChannelModels.contains(radioModel) || radioModel == .icr75 }

    /// The models Hamlib drives with `ic746pro_get_channel` / `ic746pro_set_channel`.
    static let ic746proChannelModels: Set<IcomRadioModel> = [.ic746pro, .ic7400]

    /// Reads a channel through the radio's own Hamlib `get_channel` routine (see ``SupportsNativeChannelRead``).
    public func readNativeChannel(_ number: Int, isMemory: Bool) async throws -> NativeChannel {
        if radioModel == .icr75 { return try await readR75Channel(number) }
        guard Self.ic746proChannelModels.contains(radioModel) else {
            throw RigError.unsupportedOperation("Channel reads are not implemented for \(radioModel.rawValue)")
        }
        guard (0...9999).contains(number) else { throw RigError.invalidParameter("Channel must be 0...9999") }
        return try await withCATTransaction {
            let channelBCD = Self.encodeBCD(number, digits: 4)
            try await sendFrame(CIVFrame(to: civAddress, command: [0x1A], data: [0x00] + channelBCD))
            let response = try await receiveFrame()
            if response.isNak { throw RigError.commandFailed("Radio rejected memory channel \(number)") }
            guard response.command == [0x1A], response.data.count >= 3, response.data[0] == 0x00 else {
                throw RigError.invalidResponse
            }
            var channel = NativeChannel(number: number, frequency: 0)
            channel.vfoName = nil
            channel.name = String(repeating: " ", count: 9)  // ic746.c:983
            // chanbuf is the command byte plus the data: a blank channel is 1A 00 cc cc FF.
            if response.data.count == 4, response.data[3] == 0xFF { return channel }
            guard response.data.count + 1 == 50 else { throw RigError.commandFailed("Unexpected channel record length") }
            let p = Array(response.data.dropFirst(3))

            channel.split = p[0] & 0x10 != 0
            channel.frequency = Double(try Self.littleEndianBCD(p[1...5]))
            (channel.mode, channel.width) = Self.ic746Mode(p[6], filter: Int(Int8(bitPattern: p[7])))
            channel.ctcssTone = try Self.decodeBCD(Array(p[10...12]))
            channel.ctcssSquelch = try Self.decodeBCD(Array(p[13...15]))
            channel.dcsCode = try Self.decodeBCD(Array(p[16...17]))
            channel.txFrequency = Double(try Self.littleEndianBCD(p[18...22]))
            (channel.txMode, _) = Self.ic746Mode(p[23], filter: Int(Int8(bitPattern: p[24])))
            channel.name = String(decoding: p[35..<44].prefix { $0 != 0 }, as: UTF8.self)

            let band = Int(channel.frequency) / 1_000_000
            let address: UInt8 = band < 50 ? 0x14 : band < 108 ? 0x15 : 0x16
            try await sendFrame(CIVFrame(to: civAddress, command: [0x1A], data: [0x05, address]))
            let offset = try await receiveFrame()
            guard offset.command == [0x1A], offset.data.count >= 5 else { throw RigError.invalidResponse }
            channel.offset = try Self.littleEndianBCD(offset.data[2...4]) * 100
            return channel
        }
    }

    /// `from_bcd` over little-endian bytes (the first byte holds the lowest two digits).
    static func littleEndianBCD(_ bytes: ArraySlice<UInt8>) throws -> Int {
        try decodeBCD(Array(bytes.reversed()))
    }

    /// `icom2rig_mode` for the IC-746PRO (frame.c:924) with `ic746pro_caps.filters` (ic746.c:523).
    static func ic746Mode(_ code: UInt8, filter: Int, filters: [(modes: Set<String>, width: Int)] = ic746proFilters) -> (String, Int) {
        let names: [UInt8: String] = [
            0: "LSB", 1: "USB", 2: "AM", 3: "CW", 4: "RTTY", 5: "FM", 6: "WFM", 7: "CWR", 8: "RTTYR", 0x11: "AMS",
        ]
        let mode = names[code] ?? ""
        func matches(_ modes: Set<String>) -> Bool { !mode.isEmpty && modes.contains(mode) }
        // rig_passband_normal folds CWR to CW and RTTYR to RTTY (rig.c:3382).
        let folded = mode == "CWR" ? "CW" : mode == "RTTYR" ? "RTTY" : mode
        let normal = filters.first { !folded.isEmpty && $0.modes.contains(folded) }?.width ?? 0
        let candidates = filters.filter { matches($0.modes) }
        let first = candidates.first?.width ?? 0
        let wide = candidates.dropFirst().first { $0.width > first }?.width ?? 0
        let narrow = candidates.dropFirst().first { $0.width < first }?.width ?? 0
        switch filter {
        case 1: return (mode, wide != 0 ? wide : normal)
        case 2: return (mode, wide != 0 ? normal : narrow)
        case 3: return (mode, narrow)
        default: return (mode, 0)
        }
    }

    /// ic746.c:523, in table order. SSB covers USB and LSB.
    static let ic746proFilters: [(modes: Set<String>, width: Int)] = [
        (["USB", "LSB"], 2400), (["USB", "LSB"], 1800), (["USB", "LSB"], 3000),
        (["FM"], 10000), (["FM"], 15000), (["FM"], 7000),
        (["CW", "CWR", "RTTY", "RTTYR"], 500), (["CW", "CWR", "RTTY", "RTTYR"], 250),
        (["CW", "CWR"], 2400),
        (["RTTY", "RTTYR"], 1000), (["RTTY", "RTTYR"], 350), (["RTTY", "RTTYR"], 300),
        (["AM"], 6000), (["AM"], 3000), (["AM"], 9000),
    ]
}
