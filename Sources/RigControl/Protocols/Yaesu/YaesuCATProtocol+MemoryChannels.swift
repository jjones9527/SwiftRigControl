import Foundation

// MARK: - Memory channel contents (SupportsMemoryChannels)
//
// Every newcat model this library maps (`YaesuReceiverSettingsModel`) registers
// `newcat_get_channel` / `newcat_set_channel` in Hamlib (e.g. ft991.c:434-435,
// ft891.c:341-342, ftdx101.c:385-386 at ba5c3640c). Those are the routines
// `YaesuCATProtocol+ChannelRead.swift` / `+ChannelWrite.swift` port, and the only
// ones used here:
//
//   read   `MR<ch>;` (`MT<ch>;` on FT-991/991A, FT-710, FTDX-101D/MP); `?;` is an
//          empty channel (newcat.c:7981-7992), reported as `commandFailed`.
//   write  `IF;` (frequency width), `MW<ch>…;`, `VM;` (newcat.c:7760-7925).
//
// What the record carries that `MemoryChannel` can hold: frequency, mode and one
// CTCSS tone or tone squelch from `common_ctcss_list`. The `MW` frame also carries a
// clarifier and a repeater shift *direction* (the offset itself is the radio's own
// setting, not part of the channel), and no name, split, DCS or skip flag. So a
// channel with a duplex offset is refused on write, and a read drops the shift and
// the clarifier. Writes go to the chan_list MEM and EDGE rows only (newcat.c:7784-7798).
//
// The FTX-1 has its own `ftx1_get_channel` / `ftx1_set_channel`. Its read selects the
// channel to fetch the tone and cannot tell an empty channel from a failed read, and its
// write ignores the failure of every tone, shift and clarifier command
// (`YaesuCATProtocol+FTX1Channel*.swift`), so neither can confirm a backup or a restore:
// the FTX-1 has no content access here. Models without a receiver-settings model have
// no Hamlib channel mapping and none either. Through v1.6.0 `setMemoryChannel` sent
// `MCnnn;` (a recall) and `getMemoryChannel` read the VFO; recalling a channel is
// `selectMemoryChannel(_:vfo:)`.

extension YaesuCATProtocol: ReportsMemoryContentAccess {

    var memoryContentAccess: MemoryContentAccess {
        guard memoryContentRows != nil else { return .none }
        return MemoryContentAccess(read: true, write: true, clear: false)
    }

    /// The model's chan_list rows, or nil when it has no content access here.
    var memoryContentRows: [HamlibChannelManifest.Range]? {
        guard !quirks.usesFTX1PowerCommands, let model = receiverSettingsModel else { return nil }
        return HamlibChannelManifest.entries["Yaesu " + model.rawValue]
    }

    /// What `newcat_set_channel` stores (see the file comment).
    static let memoryContentStorage = NativeChannelStorage(
        modes: Set(channelModeNames.values),
        ctcssTones: Array(commonCTCSS.prefix(50)), ctcssSquelchTones: Array(commonCTCSS.prefix(50)),
        oneToneSetting: true)  // one tone-mode digit

    private static let noContentAccess =
        "This Yaesu model has no memory-channel content read or write here; recall a channel "
        + "with selectMemoryChannel(_:vfo:)"

    /// Stores a channel's frequency, mode and CTCSS tone or tone squelch with
    /// Hamlib's `newcat_set_channel` record (`MW…;` then `VM;`).
    ///
    /// ```swift
    /// try await yaesu.setMemoryChannel(MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm,
    ///                                                toneFrequency: 88.5))
    /// ```
    ///
    /// - Parameter channel: The channel to store.
    /// - Throws: `RigError.unsupportedOperation` on models without a content write
    ///   (FTX-1, unmapped models) or for a field the record does not store (name,
    ///   split, DCS, duplex offset, scan skip); `RigError.invalidParameter` for a
    ///   channel outside the model's writable rows, a tone outside
    ///   `common_ctcss_list`, or both a tone and a tone squelch (the record has
    ///   one tone-mode digit: a combination it cannot hold, not an unsupported
    ///   field; decided 2026-12-28). All before any I/O. `RigError.commandFailed` when the
    ///   radio answers `?;`.
    public func setMemoryChannel(_ channel: MemoryChannel) async throws {
        guard let rows = memoryContentRows else { throw RigError.unsupportedOperation(Self.noContentAccess) }
        guard rows.contains(where: { channel.number >= $0.first && channel.number <= $0.last
            && ($0.type == "MEM" || $0.type == "EDGE") }) else {
            throw RigError.invalidParameter("Channel \(channel.number) is not a writable memory on this radio")
        }
        try await writeNewcatChannel(channel.nativeChannel(storing: Self.memoryContentStorage, radio: "This Yaesu model"))
    }

    /// Reads channel `number`'s stored frequency, mode and CTCSS tone with Hamlib's
    /// `newcat_get_channel` read, without selecting it.
    ///
    /// ```swift
    /// let channel = try await yaesu.getMemoryChannel(5)
    /// ```
    ///
    /// - Parameter number: Channel number in the radio's numbering.
    /// - Returns: The stored channel.
    /// - Throws: `RigError.commandFailed` for an empty channel (the radio answers
    ///   `?;`); `RigError.unsupportedOperation` on models without a content read
    ///   or for a channel whose tone mode is not CTCSS tone, tone squelch or off
    ///   (a DCS setting, which the record's reading here does not carry);
    ///   `RigError.invalidParameter` for a number outside the model's channel list.
    public func getMemoryChannel(_ number: Int) async throws -> MemoryChannel {
        guard let rows = memoryContentRows else { throw RigError.unsupportedOperation(Self.noContentAccess) }
        guard rows.contains(where: { number >= $0.first && number <= $0.last }) else {
            throw RigError.invalidParameter("Channel \(number) is outside this radio's memory list")
        }
        guard let model = receiverSettingsModel else { throw RigError.unsupportedOperation(Self.noContentAccess) }
        let (native, toneMode) = try await readNewcatChannel(number, model: model)
        guard native.frequency > 0 else { throw RigError.commandFailed("Memory channel \(number) is empty") }
        // Hamlib reads only P8 0-2 and drops the rest (see YaesuCATProtocol+ChannelRead).
        if let toneMode, !["0", "1", "2"].contains(toneMode) {
            throw RigError.unsupportedOperation(
                "Memory channel \(number) uses tone mode \(toneMode) (P8), which is not read here")
        }
        return try MemoryChannel(native: native)
    }

    /// Returns the number of memory channels.
    ///
    /// On models with a content read, the regular memories in Hamlib's channel list
    /// (its first MEM row: 99 on most, 500 on the FT-450/450D); elsewhere 100.
    ///
    /// - Returns: Memory channel count.
    public func getMemoryChannelCount() async throws -> Int {
        guard let first = memoryContentRows?.first(where: { $0.type == "MEM" }) else { return 100 }
        return first.last - first.first + 1
    }

    /// Clears a memory channel.
    ///
    /// Yaesu CAT has no memory-clear command.
    ///
    /// - Parameter number: The channel to clear.
    /// - Throws: `RigError.unsupportedOperation` always.
    public func clearMemoryChannel(_ number: Int) async throws {
        throw RigError.unsupportedOperation("Memory channel clear is not supported via Yaesu CAT protocol")
    }
}
