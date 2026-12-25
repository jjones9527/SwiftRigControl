import Foundation

// MARK: - Memory channel contents (SupportsMemoryChannels)
//
// TH-F6A and TH-F7E, built only on the port of Hamlib's `th_get_channel` /
// `th_set_channel` (`THFamilyCAT+ChannelRead.swift`, `+ChannelWrite.swift`; ba5c3640c).
// `MemoryChannel` covers the chan_list MEM rows only: the normal memories 0-399 and the
// information channels I0-I9 (420-429) (thf6a.c:163-170, thf7.c:157). Scan edges,
// priority, call and band channels have no `MemoryChannel` form (Hamlib names them
// `L0`, `Pr`, `Call V`, ... and writes them without a mode).
//
//   read   `MR 0,%03d` (`MR 0,I-%d`), a second `MR 1,...` for the transmit side of a
//          simplex channel in row 0-399, and `MNA` for the name. `N` is an empty channel,
//          reported as `commandFailed` so an export skips it.
//   write  `MW 0,...` with the whole record, `MW 1,...` for a split (row 0-399 only,
//          th.c:2473), then `MNA <ch>,<name>`.
//
// The record stores frequency, mode (FM, WFM, AM, LSB, USB, CW), name (8 characters,
// thf6a.c:160 / thf7.c:154), CTCSS tone and squelch, DCS, shift and offset, reverse,
// tuning step, lockout (scan skip) and a split. `MemoryChannel` has no tuning step:
// `th_set_channel` takes the first table step not below the channel's, so a write
// stores the 5 kHz step (th.c:2237-2238), as Hamlib does for a `channel_t` without
// one. Reverse is written off.
//
// CTCSS tones are read but not written. Hamlib's read and write disagree on the tone
// number by one: `th_get_channel` indexes the list with the number as read
// (th.c:2113, 2122) and `th_set_channel` writes the index plus one (th.c:2278, 2296).
// A backup restored through both would move every tone up one step, so a channel with
// a tone or tone squelch is refused on write until a bench check shows which side is
// right. DCS uses the index both ways and is written.

extension THFamilyCAT: SupportsMemoryChannels, ReportsMemoryContentAccess {

    var memoryContentAccess: MemoryContentAccess {
        MemoryContentAccess(read: true, write: true, clear: false)
    }

    /// The chan_list MEM row holding `number`, if any.
    private func memoryRow(_ number: Int) -> HamlibChannelManifest.Range? {
        (HamlibChannelManifest.entries["Kenwood TH-F6A"] ?? [])
            .first(where: { $0.type == "MEM" && number >= $0.first && number <= $0.last })
    }

    /// Stores a channel with Hamlib's `th_set_channel` record.
    ///
    /// The tuning step is written as 5 kHz (see the file comment).
    ///
    /// ```swift
    /// try await thf6a.setMemoryChannel(MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm,
    ///                                                name: "RPT", duplexOffset: -600_000))
    /// ```
    ///
    /// - Parameter channel: The channel, 0 ... 399 or 420 ... 429.
    /// - Throws: `RigError.unsupportedOperation` for a field not written here
    ///   (CTCSS tone and tone squelch, filter, power level, lockout); `RigError.invalidParameter` for a number outside
    ///   the memory rows, a split outside 0 ... 399 or with a duplex offset, or a value
    ///   the record cannot carry; `RigError.modeNotSupported` for another mode. All
    ///   before any I/O. `RigError.commandFailed` when the radio refuses a command.
    public func setMemoryChannel(_ channel: MemoryChannel) async throws {
        guard let row = memoryRow(channel.number) else {
            throw RigError.invalidParameter("Memory channel must be 0...399 or 420...429")
        }
        let storage = NativeChannelStorage(
            modes: Set(Self.channelModes), nameLength: 8, split: row.first == 0,
            dcsCodes: KenwoodChannelTables.commonDCS,
            maxDuplexOffset: 999_999_999,  // %09lld
            skip: true)
        let native = try channel.nativeChannel(storing: storage, radio: "TH-F6A/F7E")
        // th_get_channel reads a split only for a simplex channel.
        guard !(native.split && native.shift != "None") else {
            throw RigError.invalidParameter("A split channel cannot also have a duplex offset")
        }
        try await writeNativeChannel(native)
    }

    /// Reads memory `number`'s stored contents with Hamlib's `th_get_channel` read,
    /// without selecting it.
    ///
    /// ```swift
    /// let channel = try await thf6a.getMemoryChannel(5)
    /// ```
    ///
    /// - Parameter number: Memory number, 0 ... 399 or 420 ... 429.
    /// - Returns: The stored channel.
    /// - Throws: `RigError.commandFailed` for an empty channel (the radio answers `N`);
    ///   `RigError.invalidParameter` outside the memory rows;
    ///   `RigError.invalidResponse` for a record that does not decode.
    public func getMemoryChannel(_ number: Int) async throws -> MemoryChannel {
        guard memoryRow(number) != nil else {
            throw RigError.invalidParameter("Memory channel must be 0...399 or 420...429")
        }
        guard let native = try await readChannelContents(number) else {
            throw RigError.commandFailed("Memory channel \(number) is empty")
        }
        return try MemoryChannel(native: native)
    }

    /// Returns 400, the normal memories 0 ... 399 (the information channels
    /// 420 ... 429 are also readable).
    ///
    /// - Returns: Memory channel count.
    public func getMemoryChannelCount() async throws -> Int { 400 }

    /// Not available: Hamlib's TH backend has no channel erase.
    ///
    /// - Parameter number: Ignored.
    /// - Throws: `RigError.unsupportedOperation` always, before any I/O.
    public func clearMemoryChannel(_ number: Int) async throws {
        throw RigError.unsupportedOperation("Memory channels cannot be cleared over CAT on the TH-F6A/F7E")
    }
}
