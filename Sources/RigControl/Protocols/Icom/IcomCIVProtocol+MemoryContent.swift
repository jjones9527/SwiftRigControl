import Foundation

// MARK: - Memory content (1A 00) for radios with a manual layout
//
// The record layouts, their sources and the radios left out are in
// `IcomMemoryContentLayout.swift`.
//
// IC-7600 bench read 2026-12-10, channel 1:
//
//   1A 00 | 00 01 | 00 | 00 00 09 53 00 | 05 01 | 00 | 00 08 85 | 00 08 85 | "VE3ORF Rx "
//
// = 53.090 MHz FM FIL1, no select, no DATA, tone off, 88.5 / 88.5 Hz, name
// "VE3ORF Rx". Channel 99 read `1A 00 00 99 FF`. The wfweb IC-7600 rig file was
// fixed to the same layout (adecarolis/wfweb#108) and its maintainer reports
// writes accepted with it.
//
// `CIVFrame.parse` keeps `1A` as a one-byte command, so the reply is
// `command == [1A]` with `00` as the first data byte.
//
// Not carried by `MemoryChannel`, so neither read nor kept on a rewrite: the
// select-memory group (★1-★3, written as off), the IC-7600's D2 / D3 (read as
// DATA, written as D1), the stored tone frequencies of an unused tone type
// (written as 88.5 Hz), and on the IC-7300MK2 a transmit block whose mode,
// filter or tones differ from the receive block (only its frequency is read;
// a write copies the receive block's).

extension IcomCIVProtocol {

    func writeMemoryContent(_ channel: MemoryChannel, layout: IcomMemoryContentLayout) async throws {
        let record = try memoryContentRecord(channel, layout: layout)
        try await sendFrame(CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.advancedSettings, CIVFrame.AdvancedCode.memoryContents],
            data: record
        ))
        guard try await receiveFrame().isAck else {
            throw RigError.commandFailed("Radio rejected memory channel \(channel.number) write")
        }
    }

    func readMemoryContent(_ number: Int, layout: IcomMemoryContentLayout) async throws -> MemoryChannel {
        try Self.requireLayoutChannel(number, layout: layout)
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
        guard response.command == [CIVFrame.Command.advancedSettings],
              response.data.first == CIVFrame.AdvancedCode.memoryContents else {
            throw RigError.invalidResponse
        }
        let record = Array(response.data.dropFirst())
        guard record.count >= 3, Array(record[0...1]) == channelBCD else { throw RigError.invalidResponse }
        if record.count == 3, record[2] == 0xFF {
            throw RigError.commandFailed("Memory channel \(number) is empty")
        }
        guard record.count == layout.recordLength else { throw RigError.invalidResponse }
        return try decodeMemoryContentRecord(record, number: number, layout: layout)
    }

    /// Builds the record for `channel`, channel number first.
    func memoryContentRecord(_ channel: MemoryChannel, layout: IcomMemoryContentLayout) throws -> [UInt8] {
        try Self.requireLayoutChannel(channel.number, layout: layout)
        var unsupported: [String] = []
        if !layout.hasSplit, channel.splitEnabled == true || channel.txFrequency != nil { unsupported.append("split") }
        if channel.dcsCode != nil { unsupported.append("DCS code") }
        if channel.crossToneMode != nil { unsupported.append("cross tone") }
        // One tone-type digit per block (0 off, 1 tone, 2 TSQL): with both set and
        // no cross tone the tone would be dropped, so refuse as the banked writer
        // does (`IcomCIVProtocol+BankedMemoryContent.swift`).
        if channel.crossToneMode == nil, channel.toneFrequency != nil, channel.toneSqelchFrequency != nil {
            unsupported.append("more than one tone type")
        }
        if let offset = channel.duplexOffset, offset != 0 { unsupported.append("duplex offset") }
        if channel.skipScan == true { unsupported.append("scan skip") }
        if channel.lockout == true { unsupported.append("lockout") }
        if channel.powerLevel != nil { unsupported.append("power level") }
        guard unsupported.isEmpty else {
            throw RigError.unsupportedOperation(
                "\(layout.modelName) memory channels cannot store \(unsupported.joined(separator: ", "))")
        }

        let split = channel.splitEnabled == true
        if layout.hasSplit {
            if channel.txFrequency != nil && !split {
                throw RigError.invalidParameter("txFrequency needs splitEnabled")
            }
            if split && layout.isScanEdge(channel.number) {
                throw RigError.invalidParameter("\(layout.modelName) scan edges cannot be split")
            }
        }

        let mode = try Self.memoryMode(channel)
        let modeCode = try modeToIcomCode(mode)
        let filter: UInt8
        if let selection = channel.filterSelection {
            guard (1...3).contains(selection) else {
                throw RigError.invalidParameter("\(layout.modelName) filter selection must be 1...3")
            }
            filter = UInt8(selection)
        } else {
            filter = modeFilter(for: mode)
        }
        let dataDigit: UInt8 = isDataMode(mode) ? 0x10 : 0x00
        let toneDigit: UInt8 = channel.toneSqelchFrequency != nil ? 0x02 : channel.toneFrequency != nil ? 0x01 : 0x00

        let name = channel.name ?? ""
        guard name.utf8.count <= layout.nameLength, name.utf8.allSatisfy({ (0x20...0x7E).contains($0) }) else {
            throw RigError.invalidParameter(
                "\(layout.modelName) memory names are up to \(layout.nameLength) printable ASCII characters")
        }
        let nameBytes = Array(name.utf8) + [UInt8](repeating: 0x20, count: layout.nameLength - name.utf8.count)

        // Appended piece by piece: one seven-term `+` chain exceeded the
        // type-checker's time limit on CI's Swift (Xcode 26.3).
        func block(_ hz: UInt64) -> [UInt8] {
            var bytes = BCDEncoding.encodeFrequency(hz)
            bytes.append(contentsOf: [modeCode, filter, dataDigit | toneDigit])
            bytes.append(contentsOf: Self.memoryTone(channel.toneFrequency))
            bytes.append(contentsOf: Self.memoryTone(channel.toneSqelchFrequency))
            return bytes
        }
        var record: [UInt8] = encodeChannelNumber(channel.number)
        record.append(split ? 0x10 : 0x00)
        record.append(contentsOf: block(channel.frequency))
        if layout.hasSplit {
            // The manual recommends the receive data in the transmit block when
            // split is off (IC-7300MK2 p. 17, NOTE).
            record.append(contentsOf: block(split ? channel.txFrequency ?? channel.frequency : channel.frequency))
        }
        record.append(contentsOf: nameBytes)
        return record
    }

    /// Decodes a record (channel number first).
    func decodeMemoryContentRecord(
        _ record: [UInt8], number: Int, layout: IcomMemoryContentLayout
    ) throws -> MemoryChannel {
        guard record.count == layout.recordLength else { throw RigError.invalidResponse }
        let frequency = try BCDEncoding.decodeFrequency(Array(record[3...7]))
        let filter = record[9]
        let dataDigit = record[10] >> 4
        guard dataDigit <= layout.maxDataDigit else { throw RigError.invalidResponse }
        let isData = dataDigit != 0
        let toneType = record[10] & 0x0F
        let mode = try icomCodeToMode(record[8], filter: filter, isData: isData)
        let tone = Double(try Self.decodeBCD(Array(record[11...13]))) / 10
        let squelch = Double(try Self.decodeBCD(Array(record[14...16]))) / 10

        var split = false
        var txFrequency: UInt64?
        if layout.hasSplit, record[2] >> 4 == 1 {
            split = true
            let offset = IcomMemoryContentLayout.transmitBlockOffset
            txFrequency = try BCDEncoding.decodeFrequency(Array(record[offset..<offset + 5]))
        }
        let name = String(decoding: record[layout.nameOffset...], as: UTF8.self)
            .trimmingCharacters(in: .whitespaces)

        return MemoryChannel(
            number: number,
            frequency: frequency,
            mode: mode,
            name: name.isEmpty ? nil : name,
            splitEnabled: split ? true : nil,
            txFrequency: txFrequency,
            toneFrequency: toneType == 0x01 ? tone : nil,
            toneSqelchFrequency: toneType == 0x02 ? squelch : nil,
            filterSelection: Int(filter),
            dataMode: isData ? true : nil
        )
    }

    /// Refuses a channel number outside the record's channel field.
    static func requireLayoutChannel(_ number: Int, layout: IcomMemoryContentLayout) throws {
        guard layout.channels.contains(number) else {
            throw RigError.invalidParameter(
                "\(layout.modelName) memory channels are \(layout.channels.lowerBound)...\(layout.channels.upperBound)")
        }
    }

    /// A tone field: three bytes of big-endian BCD in tenths of a hertz. An
    /// unset tone is written as 88.5 Hz, the value the IC-7600 bench radio holds
    /// for channels without one (and Hamlib's IC-746PRO default, ic746.c:1146 and 1155).
    static func memoryTone(_ hz: Double?) -> [UInt8] {
        encodeBCD(Int(((hz ?? 88.5) * 10).rounded()), digits: 6)
    }
}
