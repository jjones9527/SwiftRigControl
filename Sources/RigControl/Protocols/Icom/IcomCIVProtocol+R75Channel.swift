import Foundation

// MARK: - IC-R75 native channel read and write (icr75_get_channel / icr75_set_channel, icr75.c:262 / :331)
//
// Both use `1A 00` with the channel as 2 bytes of big-endian BCD. The data after the
// channel is (offsets within it):
//
//   0     select byte (`01` on write; whatever the radio reports on read)
//   1-5   frequency, little-endian BCD
//   6     mode, 7 filter, 8 attenuator (BCD), 9 preamp (BCD), 10 antenna (BCD)
//   11-18 name, 8 characters
//
// Read: a reply of the command byte plus the channel and one `FF` byte (5 bytes) is a blank
// channel (skip flag set, name of eight spaces); one of 23 bytes is a record; any other length is
// RIG_ERJCTED. Attenuator and preamp are 20 when the radio's byte is non-zero. The filter
// is decoded against the IC-R75's own filter table. `read_only = 0` is RIG_ENIMPL after
// the read (refused before it here). The record carries no split, tone or shift.
// Write: the body has no levels, so attenuator and preamp are written 0. The filter byte is
// Wide/Medium/Narrow by comparing the width to the radio's normal passband, and `FF` (-1) for a width
// of 0, because this routine, unlike the IC-746PRO's, does not substitute Medium. A mode of
// None is RPRT -1 (`rig2icom_mode`). The name is cut to 8 characters and zero padded. An ACK is required.

extension IcomCIVProtocol {

    /// `icr75_caps.filters` (icr75.c:204), in table order.
    static let icr75Filters: [(modes: Set<String>, width: Int)] = [
        (["USB", "LSB", "CW", "CWR", "RTTY", "RTTYR"], 2400), (["USB", "LSB", "CW", "CWR", "RTTY", "RTTYR"], 1900),
        (["USB", "LSB", "CW", "CWR", "RTTY", "RTTYR"], 6000),
        (["AM", "AMS"], 6000), (["AM", "AMS"], 2400), (["AM", "AMS"], 15000),
        (["FM"], 15000), (["FM"], 6000),
    ]

    func readR75Channel(_ number: Int) async throws -> NativeChannel {
        guard (0...9999).contains(number) else { throw RigError.invalidParameter("Channel must be 0...9999") }
        return try await withCATTransaction {
            try await sendFrame(CIVFrame(to: civAddress, command: [0x1A], data: [0x00] + Self.encodeBCD(number, digits: 4)))
            let response = try await receiveFrame()
            if response.isNak { throw RigError.commandFailed("Radio rejected memory channel \(number)") }
            guard response.command == [0x1A], response.data.first == 0x00 else { throw RigError.invalidResponse }
            var channel = NativeChannel(number: number, frequency: 0)
            channel.skip = true
            channel.name = String(repeating: " ", count: 8)  // icr75.c:376
            let length = response.data.count + 1  // Hamlib's chan_len counts the command byte
            guard length == 23 || length == 5 else { throw RigError.commandFailed("Unexpected channel record length") }  // icr75.c:386
            if length == 5 { return channel }
            let p = Array(response.data.dropFirst(3))  // select byte first
            channel.skip = false
            channel.frequency = Double(try Self.littleEndianBCD(p[1...5]))
            (channel.mode, channel.width) = Self.ic746Mode(p[6], filter: Int(Int8(bitPattern: p[7])), filters: Self.icr75Filters)
            if try Self.decodeBCD([p[8]]) != 0 { channel.levels["ATT"] = 20 }
            if try Self.decodeBCD([p[9]]) != 0 { channel.levels["PREAMP"] = 20 }
            channel.antenna = try Self.decodeBCD([p[10]])
            channel.name = String(decoding: p[11..<19].prefix { $0 != 0 }, as: UTF8.self)
            return channel
        }
    }

    func writeR75Channel(_ channel: NativeChannel) async throws {
        guard (0...9999).contains(channel.number) else { throw RigError.invalidParameter("Channel must be 0...9999") }
        let (mode, filter) = try Self.ic746CodeAndFilter(channel.mode, width: channel.width, filters: Self.icr75Filters, defaultFilter: nil)
        var name = Array(channel.name.utf8.prefix(8))
        name += [UInt8](repeating: 0, count: 8 - name.count)
        // Built in steps: one `+` chain exceeds the Swift 6.2 type checker's limit.
        var data: [UInt8] = [0x00]
        data += Self.encodeBCD(channel.number, digits: 4)
        data.append(0x01)
        data += Self.encodeBCD(Int(channel.frequency), digits: 10).reversed()
        data += [mode, filter, 0x00, 0x00]
        data += Self.encodeBCD(channel.antenna % 100, digits: 2)
        data += name
        let payload = data
        try await withCATTransaction {
            try await sendFrame(CIVFrame(to: civAddress, command: [0x1A], data: payload))
            let response = try await receiveFrame()
            guard response.isAck else { throw RigError.commandFailed("Radio rejected the channel write") }  // icr75.c:318
        }
    }
}
