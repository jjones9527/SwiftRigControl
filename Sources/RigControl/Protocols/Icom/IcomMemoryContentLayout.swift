import Foundation

// MARK: - Icom `1A 00` memory content layouts
//
// `1A 00` (send/read memory contents) is model specific. A radio gets a layout
// here only when its CI-V reference manual gives the record byte for byte and
// that record can be addressed by `MemoryChannel.number` alone. Every other
// Icom stays on Hamlib's channel emulation (`IcomCIVProtocol+MemoryChannels.swift`).
//
// Hamlib (upstream master 814b011) has no `get_channel` / `set_channel` for any
// of these radios: the only Icom backends with their own are the IC-746PRO
// (`ic746.c`) and the IC-R75 (`icr75.c`). The layouts below therefore come from
// the manuals alone.
//
// IC-7600, Instruction Manual section 12, "Memory content setting" (p. 159), 27 bytes:
//
//   0-1    channel, big-endian BCD (0000-0099; 0100 / 0101 scan edges P1 / P2)
//   2      select memory setting (00 off, 01-03 = ★1-★3)
//   3-16   the channel block (below)
//   17-26  name, 10 characters
//
// IC-7300MK2, CI-V Reference Guide, "Memory channel content" (p. 17), 47 bytes:
//
//   0-1    channel, big-endian BCD (0001-0099; 0100 / 0101 scan edges P1 / P2)
//   2      high digit split (0 off, 1 on), low digit select memory (0 off, 1-3 = ★1-★3);
//          00 for P1 and P2
//   3-16   the receive block
//   17-30  the transmit block, "used for transmission" when split is on; the manual
//          recommends the receive block's data when split is off
//   31-46  name, 16 characters
//
// The channel block, 14 bytes, the same on both:
//
//   0-4    frequency, as `03` / `05` (little-endian BCD)
//   5, 6   mode and filter, as `04` / `06`
//   7      high digit DATA (IC-7600 0-3 = off, D1-D3; IC-7300MK2 0-1), low digit tone
//          type (0 off, 1 TONE, 2 TSQL)
//   8-10   repeater tone, 11-13 tone squelch, as `1B 00` / `1B 01` (big-endian BCD in
//          tenths of a hertz: 00 08 85 = 88.5 Hz; IC-7600 p. 159, IC-7300MK2 p. 23)
//
// A blank channel reads `1A 00 <ch> FF`, the form both manuals give for clearing
// a channel (IC-7300MK2 p. 17) and the IC-7600's bench reply for channel 99
// (2026-12-10).
//
// Not given a layout here, though their manuals define one:
//
// - IC-7100 (CI-V manual p. 20-16) and IC-9700 (CI-V manual p. 14) lead the record
//   with a byte `MemoryChannel.number` cannot carry: the memory bank (A-E, the
//   IC-7100 has 5 banks of 99) or the frequency band (144 / 430 / 1200 MHz, each
//   with its own channels). Hamlib's IC-7100 `chan_list` (1-396, marked "TBC",
//   `ic7100.c:289`) does not settle how channels map to banks. `getMemoryChannel(_:)`
//   / `setMemoryChannel(_:)` keep the emulated path, which works on the selected
//   bank or band; the records are read and written with an explicit bank or band
//   by `getMemoryChannel(_:bank:)` / `(_:band:)` and `setMemoryChannel(_:bank:)` /
//   `(_:band:)` (`IcomCIVProtocol+BankedMemoryContent.swift`).

/// The `1A 00` memory-content record of one Icom model.
struct IcomMemoryContentLayout: Sendable, Equatable {
    /// The model name used in error messages.
    let modelName: String
    /// Channel numbers the record's channel field accepts.
    let channels: ClosedRange<Int>
    /// The flags byte carries a split digit and the record a transmit block.
    let hasSplit: Bool
    /// The largest DATA digit (3 on the IC-7600: D1-D3).
    let maxDataDigit: UInt8
    /// Length of the fixed, space-padded name field.
    let nameLength: Int

    /// Length of one channel block: frequency, mode, filter, DATA/tone, two tones.
    static let blockLength = 14

    /// Offset of the transmit block.
    static let transmitBlockOffset = 3 + blockLength

    /// Offset of the name field.
    var nameOffset: Int { 3 + Self.blockLength * (hasSplit ? 2 : 1) }

    /// Length of the whole record, channel number included.
    var recordLength: Int { nameOffset + nameLength }

    /// IC-7600 (manual p. 159).
    static let ic7600 = IcomMemoryContentLayout(
        modelName: "IC-7600", channels: 0...101, hasSplit: false, maxDataDigit: 3, nameLength: 10)

    /// IC-7300MK2 (CI-V reference p. 17).
    static let ic7300MK2 = IcomMemoryContentLayout(
        modelName: "IC-7300MK2", channels: 1...101, hasSplit: true, maxDataDigit: 1, nameLength: 16)

    /// The layout for `model`, or `nil` when the radio has none.
    static func layout(for model: IcomRadioModel) -> IcomMemoryContentLayout? {
        switch model {
        case .ic7600: return .ic7600
        case .ic7300mk2: return .ic7300MK2
        default: return nil
        }
    }

    /// Whether `number` is a programmed scan edge (P1 / P2), which takes no
    /// split or select setting.
    func isScanEdge(_ number: Int) -> Bool {
        number >= 100
    }
}
