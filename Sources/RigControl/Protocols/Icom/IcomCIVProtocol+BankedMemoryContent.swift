import Foundation

// MARK: - IC-7100 / IC-9700 `1A 00` records, addressed by bank or band
//
// Both manuals lead the `1A 00` record with a byte `MemoryChannel.number`
// cannot carry, so these radios get their own entry points: a memory bank on
// the IC-7100 (A-E, `01`-`05`; IC-7100 CI-V manual p. 20-16) and a frequency
// band on the IC-9700 (144 MHz `01`, 430 MHz `02`, 1.2 GHz `03`; IC-9700 CI-V
// manual p. 14, each band with its own channels). The record, 114 bytes:
//
//   0      bank (IC-7100) / band (IC-9700)
//   1-2    channel, big-endian BCD (0001-0099; 0100-0105 scan edges 1A-3B;
//          0106-0109 call channels on the IC-7100, 0106-0107 on the IC-9700)
//   3      IC-7100: high digit split (0 off, 1 on), low digit select memory
//          (0 off, 1 on). IC-9700: high digit fixed 0, low digit select memory
//          (0 off, 1-3 = ★1-★3). 0 for scan edges and call channels.
//   4-50   the receive block (below)
//   51-97  the transmit block, "used for transmit" when split is on; the
//          manuals recommend the receive block's data when it is off
//   98-113 name, 16 characters
//
// The block, 47 bytes (manual items 5-51):
//
//   0-4    frequency, as `03` / `05` (little-endian BCD)
//   5, 6   mode and filter, as `04` / `06`
//   7      DATA, 00 / 01
//   8      high digit duplex (0 off, 1 -, 2 +; IC-9700 3 = RPS), low digit tone
//          type (0 off, 1 TONE, 2 TSQL, 3 DTCS; the IC-9700 also stores 6-9,
//          see below)
//   9      high digit digital squelch (0 off, 1 DSQL, 2 CSQL), low digit 0
//   10-12  repeater tone, 13-15 tone squelch, as `1B 00` / `1B 01` (00 08 85 = 88.5 Hz)
//   16-18  DTCS, as `1B 02`: polarity (high TX, low RX; 0 normal, 1 reverse),
//          then the three octal digits (00 00 23 = 023)
//   19     digital code squelch, as `1B 07` (BCD 00-99)
//   20-22  duplex offset, as `1A 05 0018` (IC-7100 p. 20-13): little-endian
//          BCD in 100 Hz (00 60 00 = 600 kHz)
//   23-30  UR, 31-38 R1, 39-46 R2 call signs, 8 characters each
//
// Hamlib has no `get_channel` / `set_channel` for either radio (Hamlib
// `ba5c3640c`: "Can get Channel: E", emulated from `set_mem` and VFO reads,
// on the selected bank / band), so this follows the manuals alone. The
// rigctld bridge keeps Hamlib's emulation for `h` / `H` (no bank token).
//
// Inferred, not stated by either manual: the read request is the record's
// address alone (`1A 00 <bank> <ch ch>`), the form the IC-7600 answers with
// its channel number alone (bench, 2026-12-10) and the form the IC-9700
// manual gives for reading `1A 01` band-stacking registers (band then
// register, p. 15). A blank channel is taken to read `<bank> <ch ch> FF`,
// the manuals' clear form. Unconfirmed on a radio.
//
// Split tone types. Bench, 2026-12-25: the IC-9700 held tone type 7 in a
// repeater channel (byte 8 = 0x17). Its `1A 00` table lists only 0-3 (CI-V
// manual p. 14), but its `16 5D` tone squelch function lists 00-03 and 06-09
// (p. 5): 06 DTCS(T), 07 TONE(T)/DTCS(R), 08 DTCS(T)/TSQL(R), 09 TONE(T)/TSQL(R).
// Reading the memory nibble with the `16 5D` values is inferred, not stated,
// as is which stored value each direction uses: a transmit or receive tone
// is taken from the repeater tone field (10-12) or the tone squelch field
// (13-15) as TONE and TSQL use them, and DTCS from 16-18 both ways. They map
// to `MemoryChannel.crossToneMode` (6 `.dcsTransmitOnly`, 7 `.toneToDCS`,
// 8 `.dcsToTone`, 9 `.toneToTone`) and are written back from it. The IC-7100
// has no such types (its `1A 00` table, CI-V manual p. 20-16, lists 0-3 and
// it has no `16 5D`): it refuses to read 6-9 or write a cross mode
// (`unsupportedOperation`). Any other nibble above 3 is not a tone type
// (`invalidResponse`).
//
// Not carried by `MemoryChannel`, so neither read nor kept on a rewrite: the
// select-memory setting (written as off), digital squelch and its code, the
// D-STAR call signs (written as spaces), DTCS polarity (written normal), the
// stored values of an unused tone type (written as 88.5 Hz / 023), RPS
// (read as no duplex), and a transmit block whose mode or tones differ from
// the receive block (only its frequency is read; a write copies the receive
// block's).

/// An IC-7100 memory bank (CI-V manual p. 20-16).
public enum IcomMemoryBank: UInt8, Sendable, CaseIterable {
    /// Bank A.
    case a = 0x01
    /// Bank B.
    case b = 0x02
    /// Bank C.
    case c = 0x03
    /// Bank D.
    case d = 0x04
    /// Bank E.
    case e = 0x05
}

/// An IC-9700 memory band; each band has its own channels (CI-V manual p. 14).
public enum IcomMemoryBand: UInt8, Sendable, CaseIterable {
    /// 144 MHz.
    case vhf144 = 0x01
    /// 430 MHz.
    case uhf430 = 0x02
    /// 1.2 GHz.
    case shf1200 = 0x03
}

extension IcomCIVProtocol {

    /// Length of one IC-7100 / IC-9700 channel block.
    static let bankedBlockLength = 47

    /// Channel blocks in a record: the IC-7100 stores a receive and a
    /// transmit (split) block, the IC-9700 a single one. Bench, 2026-12-25:
    /// the IC-9700 answered `1A 00 01 00 01` with 67 bytes (address, select
    /// byte, one 47-byte block, 16-byte name); the two-block reading this
    /// shipped with in wave 4 came from the IC-7100 layout and rejected it.
    var bankedBlockCount: Int { radioModel == .ic9700 ? 1 : 2 }

    /// Length of the whole record, bank / band byte included: 114 bytes on
    /// the IC-7100, 67 on the IC-9700.
    var bankedRecordLength: Int { 4 + bankedBlockCount * Self.bankedBlockLength + 16 }

    /// Reads an IC-7100 memory channel from `bank` with `1A 00`, leaving the
    /// radio as it was.
    ///
    /// ```swift
    /// let channel = try await ic7100.getMemoryChannel(12, bank: .b)
    /// ```
    ///
    /// - Parameters:
    ///   - number: 1...99, 100...105 scan edges, 106...109 call channels.
    ///   - bank: The memory bank.
    /// - Returns: The channel.
    /// - Throws: `RigError.unsupportedOperation` on other radios or for a
    ///   channel holding a tone type the IC-7100 CI-V manual does not list
    ///   (the IC-9700's split types 6-9),
    ///   `RigError.invalidParameter` for a channel out of range,
    ///   `RigError.commandFailed` for an empty or refused channel,
    ///   `RigError.invalidResponse` for a reply that is not the record.
    public func getMemoryChannel(_ number: Int, bank: IcomMemoryBank) async throws -> MemoryChannel {
        try requireBankedModel(.ic7100, number: number, last: 109)
        return try await readBankedRecord(number, group: bank.rawValue)
    }

    /// Stores an IC-7100 memory channel in `bank` with `1A 00`.
    ///
    /// ```swift
    /// let repeater = MemoryChannel(number: 12, frequency: 145_430_000, mode: .fm,
    ///                              name: "VE3RPT", toneFrequency: 103.5, duplexOffset: -600_000)
    /// try await ic7100.setMemoryChannel(repeater, bank: .b)
    /// ```
    ///
    /// - Parameters:
    ///   - channel: The channel; `channel.number` as in ``getMemoryChannel(_:bank:)``.
    ///   - bank: The memory bank.
    /// - Throws: `RigError.unsupportedOperation` on other radios or for a field
    ///   the record cannot carry, `RigError.invalidParameter` for a value out of
    ///   range, `RigError.commandFailed` when the radio refuses the record.
    public func setMemoryChannel(_ channel: MemoryChannel, bank: IcomMemoryBank) async throws {
        try requireBankedModel(.ic7100, number: channel.number, last: 109)
        try await writeBankedRecord(channel, group: bank.rawValue, hasSplit: true)
    }

    /// Reads an IC-9700 memory channel from `band` with `1A 00`, leaving the
    /// radio as it was. A split tone type (TONE(T)/DTCS(R) and the like) reads
    /// as ``MemoryChannel/crossToneMode``.
    ///
    /// ```swift
    /// let channel = try await ic9700.getMemoryChannel(3, band: .uhf430)
    /// if channel.crossToneMode == .toneToDCS { print(channel.toneFrequency!, channel.dcsCode!) }
    /// ```
    ///
    /// - Parameters:
    ///   - number: 1...99, 100...105 scan edges, 106...107 call channels.
    ///   - band: The band whose channel to read.
    /// - Returns: The channel.
    /// - Throws: `RigError.unsupportedOperation` on other radios,
    ///   `RigError.invalidParameter` for a channel out of range,
    ///   `RigError.commandFailed` for an empty or refused channel,
    ///   `RigError.invalidResponse` for a reply that is not the record.
    public func getMemoryChannel(_ number: Int, band: IcomMemoryBand) async throws -> MemoryChannel {
        try requireBankedModel(.ic9700, number: number, last: 107)
        return try await readBankedRecord(number, group: band.rawValue)
    }

    /// Stores an IC-9700 memory channel in `band` with `1A 00`. The record has
    /// no split setting, so a split channel is refused. A channel with a
    /// ``MemoryChannel/crossToneMode`` is refused too, before any I/O: the
    /// radio reports its split tone types (6-9) on a read but rejects them in
    /// a write (bench 2026-12-30), so set those on the radio.
    ///
    /// ```swift
    /// try await ic9700.setMemoryChannel(
    ///     MemoryChannel(number: 3, frequency: 432_100_000, mode: .usb), band: .uhf430)
    /// try await ic9700.setMemoryChannel(
    ///     MemoryChannel(number: 4, frequency: 146_745_000, mode: .fm, toneFrequency: 110.9,
    ///                   duplexOffset: -600_000),
    ///     band: .vhf144)
    /// ```
    ///
    /// - Parameters:
    ///   - channel: The channel; `channel.number` as in ``getMemoryChannel(_:band:)``.
    ///   - band: The band to store it in.
    /// - Throws: As ``setMemoryChannel(_:bank:)``.
    public func setMemoryChannel(_ channel: MemoryChannel, band: IcomMemoryBand) async throws {
        try requireBankedModel(.ic9700, number: channel.number, last: 107)
        try await writeBankedRecord(channel, group: band.rawValue, hasSplit: false)
    }

    private func requireBankedModel(_ model: IcomRadioModel, number: Int, last: Int) throws {
        guard radioModel == model else {
            throw RigError.unsupportedOperation("\(model.rawValue) memory addressing is not available on \(radioModel.rawValue)")
        }
        guard (1...last).contains(number) else {
            throw RigError.invalidParameter("\(model.rawValue) memory channels are 1...\(last)")
        }
    }

    private func readBankedRecord(_ number: Int, group: UInt8) async throws -> MemoryChannel {
        let address = [group] + encodeChannelNumber(number)
        let record: [UInt8] = try await withCATTransaction {
            try await sendFrame(CIVFrame(
                to: civAddress,
                command: [CIVFrame.Command.advancedSettings, CIVFrame.AdvancedCode.memoryContents],
                data: address))
            let response = try await receiveFrame()
            if response.isNak { throw RigError.commandFailed("Radio rejected memory channel \(number)") }
            guard response.command == [CIVFrame.Command.advancedSettings],
                  response.data.first == CIVFrame.AdvancedCode.memoryContents else {
                throw RigError.invalidResponse
            }
            return Array(response.data.dropFirst())
        }
        guard record.count >= 4, Array(record[0...2]) == address else { throw RigError.invalidResponse }
        if record.count == 4, record[3] == 0xFF {
            throw RigError.commandFailed("Memory channel \(number) is empty")
        }
        return try decodeBankedRecord(record, number: number)
    }

    private func writeBankedRecord(_ channel: MemoryChannel, group: UInt8, hasSplit: Bool) async throws {
        let record = try bankedRecord(channel, group: group, hasSplit: hasSplit)
        try await withCATTransaction {
            try await sendFrame(CIVFrame(
                to: civAddress,
                command: [CIVFrame.Command.advancedSettings, CIVFrame.AdvancedCode.memoryContents],
                data: record))
            guard try await receiveFrame().isAck else {
                throw RigError.commandFailed("Radio rejected memory channel \(channel.number) write")
            }
        }
    }

    /// Builds the 114-byte record for `channel`, bank / band byte first.
    func bankedRecord(_ channel: MemoryChannel, group: UInt8, hasSplit: Bool) throws -> [UInt8] {
        var unsupported: [String] = []
        if !hasSplit, channel.splitEnabled == true || channel.txFrequency != nil { unsupported.append("split") }
        if channel.skipScan == true { unsupported.append("scan skip") }
        if channel.lockout == true { unsupported.append("lockout") }
        if channel.powerLevel != nil { unsupported.append("power level") }
        // The IC-9700 reports tone types 6-9 but takes only 0-3 in a `1A 00`
        // write, as its manual's `1A 00` table lists (p. 14). Bench 2026-12-30,
        // 144 MHz channel 99: a byte-for-byte copy of a stored type 7 record
        // was answered `FA`, in memory and in VFO mode; the same record with
        // the nibble set to 0, 1, 2 or 3 was stored, and 4-9 were all `FA`.
        if channel.crossToneMode != nil, radioModel == .ic9700 {
            throw RigError.unsupportedOperation(
                "The IC-9700 rejects a memory write with a cross tone type; set it on the radio")
        }
        if channel.crossToneMode != nil { unsupported.append("cross tone") }
        let tones = [channel.toneFrequency != nil, channel.toneSqelchFrequency != nil, channel.dcsCode != nil]
        if channel.crossToneMode == nil, tones.filter({ $0 }).count > 1 { unsupported.append("more than one tone type") }
        guard unsupported.isEmpty else {
            throw RigError.unsupportedOperation(
                "\(radioModel.rawValue) memory channels cannot store \(unsupported.joined(separator: ", "))")
        }
        try channel.validateCrossTone()
        let split = channel.splitEnabled == true
        if channel.txFrequency != nil && !split { throw RigError.invalidParameter("txFrequency needs splitEnabled") }
        if split && channel.number >= 100 {
            throw RigError.invalidParameter("Scan edges and call channels cannot be split")
        }

        let mode = try Self.memoryMode(channel)
        let filter: UInt8
        if let selection = channel.filterSelection {
            guard (1...3).contains(selection) else { throw RigError.invalidParameter("Filter selection must be 1...3") }
            filter = UInt8(selection)
        } else {
            filter = modeFilter(for: mode)
        }
        let duplex: UInt8 = switch channel.duplexOffset ?? 0 { case ..<0: 0x10; case 1...: 0x20; default: 0x00 }
        let offsetUnits = abs(channel.duplexOffset ?? 0) / 100
        guard abs(channel.duplexOffset ?? 0) % 100 == 0, offsetUnits <= 99_999 else {
            throw RigError.invalidParameter("Duplex offset must be a multiple of 100 Hz below 10 MHz")
        }
        let toneType: UInt8 = if let cross = channel.crossToneMode {
            Self.crossToneType(cross)
        } else {
            channel.toneFrequency != nil ? 1 : channel.toneSqelchFrequency != nil ? 2 : channel.dcsCode != nil ? 3 : 0
        }
        let dcs = channel.dcsCode ?? 23
        guard (0...777).contains(dcs), String(dcs).allSatisfy({ ("0"..."7").contains($0) }) else {
            throw RigError.invalidParameter("DCS code digits must be octal")
        }
        let name = channel.name ?? ""
        guard name.utf8.count <= 16, name.utf8.allSatisfy({ (0x20...0x7E).contains($0) }) else {
            throw RigError.invalidParameter("Memory names are up to 16 printable ASCII characters")
        }

        let modeCode = try modeToIcomCode(mode)
        let isData = isDataMode(mode)
        func block(_ hz: UInt64) -> [UInt8] {
            var bytes = BCDEncoding.encodeFrequency(hz)
            bytes.append(contentsOf: [modeCode, filter, isData ? 0x01 : 0x00, duplex | toneType, 0x00])
            bytes.append(contentsOf: Self.memoryTone(channel.toneFrequency))
            bytes.append(contentsOf: Self.memoryTone(channel.toneSqelchFrequency))
            bytes.append(0x00)
            bytes.append(contentsOf: Self.encodeBCD(dcs, digits: 4))
            bytes.append(0x00)
            bytes.append(contentsOf: Array(Self.encodeBCD(offsetUnits, digits: 6).reversed()))
            bytes.append(contentsOf: [UInt8](repeating: 0x20, count: 24))
            return bytes
        }
        var record = [group] + encodeChannelNumber(channel.number)
        record.append(split ? 0x10 : 0x00)
        record.append(contentsOf: block(channel.frequency))
        if bankedBlockCount == 2 {
            record.append(contentsOf: block(split ? channel.txFrequency ?? channel.frequency : channel.frequency))
        }
        record.append(contentsOf: Array(name.utf8) + [UInt8](repeating: 0x20, count: 16 - name.utf8.count))
        return record
    }

    /// IC-9700 split tone types by memory nibble, as the CI-V manual's `16 5D`
    /// table numbers them (p. 5: 06 DTCS(T), 07 TONE(T)/DTCS(R), 08 DTCS(T)/TSQL(R),
    /// 09 TONE(T)/TSQL(R)). See the file header.
    static func crossToneType(_ cross: CrossToneMode) -> UInt8 {
        switch cross {
        case .dcsTransmitOnly: 6
        case .toneToDCS: 7
        case .dcsToTone: 8
        case .toneToTone: 9
        }
    }

    /// ``crossToneType(_:)`` by nibble.
    static let crossToneTypes = Dictionary(uniqueKeysWithValues: CrossToneMode.allCases.map { (crossToneType($0), $0) })

    /// Decodes a record (bank / band byte first; see ``bankedRecordLength``).
    func decodeBankedRecord(_ record: [UInt8], number: Int) throws -> MemoryChannel {
        guard record.count == bankedRecordLength else { throw RigError.invalidResponse }
        let rx = Array(record[4..<4 + Self.bankedBlockLength])
        let frequency = try BCDEncoding.decodeFrequency(Array(rx[0...4]))
        guard rx[7] <= 1 else { throw RigError.invalidResponse }
        let isData = rx[7] == 1
        let mode = try icomCodeToMode(rx[5], filter: rx[6], isData: isData)
        let duplex = rx[8] >> 4
        let toneType = rx[8] & 0x0F
        let cross = Self.crossToneTypes[toneType]
        if cross != nil, radioModel != .ic9700 {
            throw RigError.unsupportedOperation(
                "\(radioModel.rawValue) memory channel \(number) holds tone type \(toneType), "
                + "which its CI-V manual does not list")
        }
        guard toneType <= 3 || cross != nil else { throw RigError.invalidResponse }
        let tone = Double(try Self.decodeBCD(Array(rx[10...12]))) / 10
        let squelch = Double(try Self.decodeBCD(Array(rx[13...15]))) / 10
        let dcs = try Self.decodeBCD(Array(rx[17...18]))
        let offset = try Self.decodeBCD(Array(rx[20...22].reversed())) * 100

        var txFrequency: UInt64?
        let split = radioModel == .ic7100 && record[3] >> 4 == 1
        if split {
            let tx = 4 + Self.bankedBlockLength
            txFrequency = try BCDEncoding.decodeFrequency(Array(record[tx..<tx + 5]))
        }
        let name = String(decoding: record[(4 + bankedBlockCount * Self.bankedBlockLength)...], as: UTF8.self)
            .trimmingCharacters(in: .whitespaces)

        return MemoryChannel(
            number: number,
            frequency: frequency,
            mode: mode,
            name: name.isEmpty ? nil : name,
            splitEnabled: split ? true : nil,
            txFrequency: txFrequency,
            toneFrequency: toneType == 1 || cross?.transmitsTone == true ? tone : nil,
            toneSqelchFrequency: toneType == 2 || cross?.receivesTone == true ? squelch : nil,
            dcsCode: toneType == 3 || cross?.usesDCS == true ? dcs : nil,
            crossToneMode: cross,
            duplexOffset: duplex == 1 ? -offset : duplex == 2 ? offset : nil,
            filterSelection: Int(rx[6]),
            dataMode: isData ? true : nil
        )
    }
}
