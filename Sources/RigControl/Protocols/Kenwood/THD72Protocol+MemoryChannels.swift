import Foundation

// MARK: - Memory channel contents (SupportsMemoryChannels)
//
// Built only on the port of Hamlib's own `get_channel` / `set_channel`
// (`THD72Protocol+ChannelRead.swift`, `+ChannelWrite.swift`; ba5c3640c):
//
//   read   TH-D72/D72A: `ME %03d` then `MN %03d` (thd72_get_channel, thd72.c:1390).
//          TH-D74/D75: `ME %03d` (thd74_get_channel, thd74.c:2388). Memories 0-999 on all four
//          (thd72.c:1705, thd74.c:2774 and 2925). An `N` answer is an empty
//          channel, reported as `commandFailed` so an export skips it.
//   write  None. `thd72_set_channel` is a stub answering -RIG_EINVAL (thd72.c:1269-1274),
//          `thd74_set_channel` is -RIG_ENIMPL on the TH-D74 (thd74.c:2158), and on the
//          TH-D75 it refuses a channel without a tuning step from its tables, which
//          `MemoryChannel` does not carry, so no import could succeed.
//   clear  TH-D75 only: `thd74_set_channel` with frequency 0 erases (`ME %03d,`,
//          thd74.c:2169, thd75_erase_me at thd74.c:427).
//
// What a read keeps: frequency, mode (FM, FM-N, AM; D-STAR and the rest on the
// TH-D74/D75), name (TH-D72/D72A), CTCSS tone and squelch, DCS (on the TH-D74/D75 a
// cross tone reads as `crossToneMode`), duplex offset and,
// on the TH-D74/D75, odd split and scan skip. The tuning step and the D-STAR fields
// are dropped. The TH-D72 record is decoded at Hamlib's fixed offsets
// (thd72_parse_channel, thd72.c:1276); frequency, mode, tone, shift, offset and
// name matched a TH-D72A on the bench (2026-12-25, channels 1-8).

extension THD72Protocol: SupportsMemoryChannels, ReportsMemoryContentAccess {

    var memoryContentAccess: MemoryContentAccess {
        MemoryContentAccess(read: true, write: false, clear: isTHD75)
    }

    /// Memories `thd72_get_channel` / `thd74_get_channel` address.
    static let memoryChannels = 0...999

    /// Not available: Hamlib has no working memory write for these radios (see
    /// the file comment). Select a memory with ``selectMemoryChannel(_:vfo:)``.
    ///
    /// - Parameter channel: Ignored.
    /// - Throws: `RigError.unsupportedOperation` always, before any I/O.
    public func setMemoryChannel(_ channel: MemoryChannel) async throws {
        switch family {
        case .thd72:
            throw RigError.unsupportedOperation("Hamlib's TH-D72 channel write is a stub (thd72.c:1269); "
                                                + "memory channels cannot be written over CAT")
        case .thd74:
            throw RigError.unsupportedOperation(isTHD75
                ? "TH-D75 memory writes need a tuning step, which MemoryChannel does not carry"
                : "Hamlib has no TH-D74 channel write (thd74.c:2158)")
        }
    }

    /// Reads memory `number`'s stored contents (`ME`, and `MN` for the name on the
    /// TH-D72/D72A), without selecting it.
    ///
    /// ```swift
    /// let channel = try await thd72.getMemoryChannel(5)
    /// print(channel.frequency, channel.name ?? "")
    /// ```
    ///
    /// - Parameter number: Memory number, 0 ... 999.
    /// - Returns: The stored channel.
    /// - Throws: `RigError.commandFailed` for an empty channel (the radio answers
    ///   `N`) or a refused read; `RigError.invalidParameter` outside 0 ... 999;
    ///   `RigError.invalidResponse` for a record that does not decode.
    public func getMemoryChannel(_ number: Int) async throws -> MemoryChannel {
        guard Self.memoryChannels.contains(number) else {
            throw RigError.invalidParameter("Memory channel must be 0...999")
        }
        guard let native = try await readChannelContents(number) else {
            throw RigError.commandFailed("Memory channel \(number) is empty")
        }
        return try MemoryChannel(native: native, crossTones: family == .thd74)  // cross selectors 0-3
    }

    /// Returns 1000, the memories 0 ... 999.
    ///
    /// - Returns: Memory channel count.
    public func getMemoryChannelCount() async throws -> Int {
        Self.memoryChannels.count
    }

    /// Erases memory `number` on the TH-D75 (`ME %03d,`, then a read must answer `N`).
    ///
    /// ```swift
    /// try await thd75.clearMemoryChannel(5)
    /// ```
    ///
    /// - Parameter number: Memory number, 0 ... 999.
    /// - Throws: `RigError.unsupportedOperation` on the TH-D72, TH-D72A and TH-D74,
    ///   before any I/O; `RigError.invalidParameter` outside 0 ... 999.
    public func clearMemoryChannel(_ number: Int) async throws {
        guard isTHD75 else {
            throw RigError.unsupportedOperation("Memory channels cannot be cleared over CAT on this radio")
        }
        guard Self.memoryChannels.contains(number) else {
            throw RigError.invalidParameter("Memory channel must be 0...999")
        }
        try await writeNativeChannel(NativeChannel(number: number))
    }
}
