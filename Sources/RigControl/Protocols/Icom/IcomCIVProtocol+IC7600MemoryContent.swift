import Foundation

// MARK: - IC-7600 memory content (1A 00)
//
// IC-7600 Instruction Manual, section 12 "Control command", "Memory content
// setting" (p. 159). The record after `1A 00`, 27 bytes:
//
//   0-1    channel, big-endian BCD (0000-0099; 0100 / 0101 scan edges P1 / P2)
//   2      select memory setting (00 off, 01-03 = ★1-★3)
//   3-7    frequency, as `03` / `05` (little-endian BCD)
//   8, 9   mode and filter, as `04` / `06`
//   10     high digit DATA (0 off, 1-3 D1-D3), low digit tone (0 off, 1 TONE, 2 TSQL)
//   11-13  repeater tone, 14-16 tone squelch, as `1B 00` / `1B 01`
//          (big-endian BCD in tenths of a hertz: 00 08 85 = 88.5 Hz)
//   17-26  name, 10 characters
//
// A blank channel reads `1A 00 <ch> FF`. Bench read 2026-12-10, channel 1:
//
//   1A 00 | 00 01 | 00 | 00 00 09 53 00 | 05 01 | 00 | 00 08 85 | 00 08 85 | "VE3ORF Rx "
//
// = 53.090 MHz FM FIL1, no select, no DATA, tone off, 88.5 / 88.5 Hz, name
// "VE3ORF Rx". Channel 99 read `1A 00 00 99 FF`.
//
// Hamlib has no IC-7600 `get_channel` / `set_channel` (ic7600.c, 8e7062d); the
// wfweb IC-7600 rig file was fixed to this layout (`%1.2b %3.1c %4.5f %9.1g
// %10.1h %11.1k %12.3n %15.3o %18.10z`, adecarolis/wfweb#108) and its
// maintainer reports writes accepted with it.

extension IcomCIVProtocol {

    /// Length of the IC-7600 `1A 00` record, channel number included.
    static let ic7600MemoryRecordLength = 27

    func writeIC7600MemoryContent(_ channel: MemoryChannel) async throws {
        let record = try ic7600MemoryRecord(channel)
        try await sendFrame(CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.advancedSettings, CIVFrame.AdvancedCode.memoryContents],
            data: record
        ))
        guard try await receiveFrame().isAck else {
            throw RigError.commandFailed("Radio rejected memory channel \(channel.number) write")
        }
    }

    func readIC7600MemoryContent(_ number: Int) async throws -> MemoryChannel {
        let channelBCD = encodeChannelNumber(number)
        try await sendFrame(CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.advancedSettings, CIVFrame.AdvancedCode.memoryContents],
            data: channelBCD
        ))
        let response = try await receiveFrame()
        if response.isNak {
            throw RigError.commandFailed("Radio rejected memory channel \(number)")
        }
        // `CIVFrame.parse` does not split a sub-command off `1A`.
        guard response.command == [CIVFrame.Command.advancedSettings],
              response.data.first == CIVFrame.AdvancedCode.memoryContents else {
            throw RigError.invalidResponse
        }
        let record = Array(response.data.dropFirst())
        guard record.count >= 3, Array(record[0...1]) == channelBCD else { throw RigError.invalidResponse }
        if record.count == 3, record[2] == 0xFF {
            throw RigError.commandFailed("Memory channel \(number) is empty")
        }
        guard record.count == Self.ic7600MemoryRecordLength else { throw RigError.invalidResponse }
        return try decodeIC7600MemoryRecord(record, number: number)
    }

    /// Builds the 27-byte record for `channel`.
    func ic7600MemoryRecord(_ channel: MemoryChannel) throws -> [UInt8] {
        var unsupported: [String] = []
        if channel.splitEnabled == true || channel.txFrequency != nil { unsupported.append("split") }
        if channel.dcsCode != nil { unsupported.append("DCS code") }
        if let offset = channel.duplexOffset, offset != 0 { unsupported.append("duplex offset") }
        if channel.skipScan == true { unsupported.append("scan skip") }
        if channel.lockout == true { unsupported.append("lockout") }
        if channel.powerLevel != nil { unsupported.append("power level") }
        guard unsupported.isEmpty else {
            throw RigError.unsupportedOperation(
                "IC-7600 memory channels cannot store \(unsupported.joined(separator: ", "))")
        }

        let mode = try Self.memoryMode(channel)
        let modeCode = try modeToIcomCode(mode)
        let filter: UInt8
        if let selection = channel.filterSelection {
            guard (1...3).contains(selection) else {
                throw RigError.invalidParameter("IC-7600 filter selection must be 1...3")
            }
            filter = UInt8(selection)
        } else {
            filter = modeFilter(for: mode)
        }
        let dataDigit: UInt8 = isDataMode(mode) ? 0x10 : 0x00
        let toneDigit: UInt8 = channel.toneSqelchFrequency != nil ? 0x02 : channel.toneFrequency != nil ? 0x01 : 0x00

        let name = channel.name ?? ""
        guard name.count <= 10, name.utf8.allSatisfy({ (0x20...0x7E).contains($0) }) else {
            throw RigError.invalidParameter("IC-7600 memory names are up to 10 printable ASCII characters")
        }
        let nameBytes = Array(name.utf8) + [UInt8](repeating: 0x20, count: 10 - name.utf8.count)

        // Appended piece by piece: one seven-term `+` chain exceeded the
        // type-checker's time limit on CI's Swift (Xcode 26.3).
        var record: [UInt8] = encodeChannelNumber(channel.number)
        record.append(0x00)
        record.append(contentsOf: BCDEncoding.encodeFrequency(channel.frequency))
        record.append(contentsOf: [modeCode, filter, dataDigit | toneDigit])
        record.append(contentsOf: Self.ic7600Tone(channel.toneFrequency))
        record.append(contentsOf: Self.ic7600Tone(channel.toneSqelchFrequency))
        record.append(contentsOf: nameBytes)
        return record
    }

    /// Decodes a 27-byte record (channel number first).
    func decodeIC7600MemoryRecord(_ record: [UInt8], number: Int) throws -> MemoryChannel {
        let frequency = try BCDEncoding.decodeFrequency(Array(record[3...7]))
        let filter = record[9]
        let isData = record[10] >> 4 != 0
        let toneType = record[10] & 0x0F
        let mode = try icomCodeToMode(record[8], filter: filter, isData: isData)
        let tone = Double(try Self.decodeBCD(Array(record[11...13]))) / 10
        let squelch = Double(try Self.decodeBCD(Array(record[14...16]))) / 10
        let name = String(decoding: record[17...26], as: UTF8.self).trimmingCharacters(in: .whitespaces)

        return MemoryChannel(
            number: number,
            frequency: frequency,
            mode: mode,
            name: name.isEmpty ? nil : name,
            toneFrequency: toneType == 0x01 ? tone : nil,
            toneSqelchFrequency: toneType == 0x02 ? squelch : nil,
            filterSelection: Int(filter),
            dataMode: isData ? true : nil
        )
    }

    /// A tone field: three bytes of big-endian BCD in tenths of a hertz. An
    /// unset tone is written as 88.5 Hz, the value the bench radio holds for
    /// channels without one (and Hamlib's IC-746PRO default, ic746.c:1146 and 1155).
    static func ic7600Tone(_ hz: Double?) -> [UInt8] {
        encodeBCD(Int(((hz ?? 88.5) * 10).rounded()), digits: 6)
    }
}
