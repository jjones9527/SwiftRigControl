import Foundation

// MARK: - Memory channel contents (SupportsMemoryChannels)
//
// Hamlib reads and writes a Kenwood HF channel's contents only on the models
// that register their own `get_channel` / `set_channel` (ba5c3640c):
//
//   kenwood_get_channel + kenwood_set_channel  TS-450S (ts450s.c:265-266), TS-690S (ts690.c:201-202),
//                                              TS-940S (ts940.c:188-189)
//   kenwood_get_channel + ts570_set_channel    TS-570D/S (ts570.c:1080-1081, 1273-1274)
//   kenwood_get_channel + ts850_set_channel    TS-850S (ts850.c:250-251)
//   ts2000_get_channel + ts2000_set_channel    TS-2000 (ts2000.c:1936-1937), TX-500 (tx500.c:319-320),
//                                              PiHPSDR (pihpsdr.c:304-305, its own copies)
//
// Those are the routines `KenwoodProtocol+ChannelRead.swift` / `+ChannelWrite.swift`
// port, and the only ones used here. Every other Kenwood HF model (TS-480, TS-590S/SG,
// TS-870S, TS-890S, TS-950S/SDX, TS-990S and the Kenwood-protocol Flex, QRP Labs,
// Hamgeek and DL2MAN radios) has no content read or write in Hamlib, so
// `getMemoryChannel` / `setMemoryChannel` throw `unsupportedOperation` there. Through
// v1.6.0 they sent `MCnnn;` (recall) and read the VFO back instead; recalling a channel
// is `selectMemoryChannel(_:vfo:)` (`MCnnn;`, `KenwoodProtocol+MemorySelection.swift`).
//
// `ts570_set_channel` (TS-570D/S, TS-850S) writes the transmit side of a channel without
// split with a NUL mode character, which ends the C string mid-frame: the radio gets
// `MW1 cc00000000000;` (ts570.c:705, 736; ts850.c:526, 556). That is not a write a
// backup can rely on, so on those three models only split channels are written: with
// a split both frames are whole (`mode_to_char` knows every mode offered here).
// The `0` after the mode is always written, so the lockout flag is not stored.
//
// Tones: the write numbers them from 1 in `kenwood38_ctcss_list` (01 = 67.0 Hz,
// ts570.c:708-723, ts850.c:529-544) and `kenwood_get_channel` reads the same field
// from 0 (kenwood.c:6619-6631 at ba5c3640c). Hamlib's own tables settle it for the
// write: these backends set `tone_table_base = 1` (ts570.c:59, ts850.c:65), which
// `kenwood_set_ctcss_tone` / `kenwood_get_ctcss_tone` use for `TN`
// (kenwood.c:5345-5350, 5427-5445), and the TS-2000, whose memory record is the same
// family, reads and writes its tone numbers from 1 (ts2000.c:1370, 1641-1642).
// `kenwood_get_channel` is generic code that ignores `tone_table_base`. So tones are written as Hamlib
// writes them, and ``getMemoryChannel(_:)`` reads them from 1 (divergence from
// kenwood_get_channel, so a channel exported and imported keeps its tone). The
// rigctld `h` read keeps Hamlib's 0-based reading.

extension KenwoodProtocol: ReportsMemoryContentAccess {

    var memoryContentAccess: MemoryContentAccess {
        guard memoryContentChannels != nil else { return .none }
        return MemoryContentAccess(read: true, write: memoryContentStorage != nil, clear: false)
    }

    /// The chan_list MEM and EDGE rows the model's `get_channel` addresses, or nil
    /// when Hamlib has no `get_channel` for it.
    var memoryContentChannels: ClosedRange<Int>? {
        switch receiverSettingsModel {
        case .ts2000?, .tx500?, .pihpsdr?:
            return 0...299  // ts2000.c:1761, tx500.c:173, pihpsdr.c:142
        case .ts570d?, .ts570s?, .ts850s?:
            return 0...99  // ts570.c:964-965 and 1147-1148, ts850.c:151-152
        default:
            guard readsMemoryChannelFromIF else { return nil }
            // ts940.c:121-123; ts450s.c:171-172, ts690.c:118-119.
            return usesTS940Channels ? 0...9 : 0...99
        }
    }

    /// What the model's `set_channel` stores, or nil when channels are not written here.
    var memoryContentStorage: NativeChannelStorage? {
        // The mode is one character, `'0' + index` (kenwood.c:6764, ts2000.c:1641):
        // only the table's first ten entries are digits.
        let table = usesTS940Channels ? Self.ts940ChannelModes : Self.kenwoodChannelModes
        let modes = Set(table.prefix(10).filter { !$0.isEmpty })
        switch receiverSettingsModel {
        case .ts2000?, .tx500?, .pihpsdr?:
            let tones = receiverSettingsModel == .pihpsdr ? YaesuCATProtocol.commonCTCSS : KenwoodChannelTables.ts2000CTCSS
            return NativeChannelStorage(
                modes: modes, nameLength: 7,  // chan_desc_sz, ts2000.c:1758
                split: true, ctcssTones: tones, ctcssSquelchTones: tones, dcsCodes: KenwoodChannelTables.commonDCS,
                oneToneSetting: true,  // one squelch-type digit (ts2000.c:1540, 1560, 1580: the last one set wins)
                maxDuplexOffset: 999_999_999,  // %09d
                skip: true)
        case .ts570d?, .ts570s?, .ts850s?:
            // `mode_to_char` (ts570.c:165-190, ts850.c's copy): every other mode is NUL.
            // One tone (encode) field, numbered from 1 (see the file comment).
            return NativeChannelStorage(modes: ["LSB", "USB", "CW", "CWR", "FM", "AM", "RTTY", "RTTYR"], split: true,
                                        ctcssTones: KenwoodChannelTables.kenwood38CTCSS)
        default:
            guard readsMemoryChannelFromIF else { return nil }
            // kenwood_set_channel: frequency, mode, lockout and the transmit side; these
            // models have no CTCSS list (refused in writeGenericChannel).
            return NativeChannelStorage(modes: modes, split: true, skip: true)
        }
    }

    /// The TS-570D/S and TS-850S write through `ts570_set_channel` / `ts850_set_channel`.
    private var usesTS570ChannelWrite: Bool {
        [.ts570d, .ts570s, .ts850s].contains(receiverSettingsModel)
    }

    private static let noContentAccess =
        "This Kenwood model has no memory-channel content read or write over CAT (Hamlib has no "
        + "get_channel/set_channel for it); recall a channel with selectMemoryChannel(_:vfo:)"

    /// Stores a channel's contents with the model's Hamlib `set_channel` record.
    ///
    /// TS-2000, TX-500 and PiHPSDR store frequency, mode, name (7 characters),
    /// split, one of tone / tone squelch / DCS, duplex offset and scan skip
    /// (`MW0` and, for a split, `MW1`). TS-450S, TS-690S and TS-940S store
    /// frequency, mode, split and scan skip. TS-570D/S and TS-850S store
    /// frequency, mode and tone of split channels only (`MW0` then `MW1`): Hamlib's
    /// `ts570_set_channel` cuts the transmit frame of a channel without split short.
    ///
    /// ```swift
    /// try await kenwood.setMemoryChannel(MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm,
    ///                                                  toneFrequency: 88.5, duplexOffset: -600_000))
    /// ```
    ///
    /// - Parameter channel: The channel to store.
    /// - Throws: `RigError.unsupportedOperation` on models without a content write,
    ///   or for a field the record does not store; `RigError.invalidParameter` for a
    ///   channel number outside the model's list or a value the record cannot carry,
    ///   including more than one of tone, tone squelch and DCS on the TS-2000, TX-500
    ///   and PiHPSDR (one squelch-type digit: a combination the record cannot hold,
    ///   not an unsupported field; decided 2026-12-28);
    ///   `RigError.modeNotSupported` for a mode it cannot store. All before any I/O.
    public func setMemoryChannel(_ channel: MemoryChannel) async throws {
        guard let channels = memoryContentChannels else { throw RigError.unsupportedOperation(Self.noContentAccess) }
        guard let storage = memoryContentStorage else { throw RigError.unsupportedOperation(Self.noContentAccess) }
        guard channels.contains(channel.number) else {
            throw RigError.invalidParameter("Memory channel must be \(channels.lowerBound)...\(channels.upperBound)")
        }
        let native = try channel.nativeChannel(storing: storage, radio: "This Kenwood model")
        if usesTS570ChannelWrite && !native.split {
            throw RigError.unsupportedOperation(
                "TS-570 and TS-850 memory writes need a split channel: Hamlib's ts570_set_channel "
                + "truncates the transmit-side frame of a channel without split")
        }
        try await writeNativeChannel(native)
    }

    /// Reads channel `number`'s stored contents with the model's Hamlib `get_channel`
    /// read (`MR0…` and `MR1…`), without selecting it.
    ///
    /// Supported on the TS-2000, TX-500, PiHPSDR, TS-450S, TS-570D/S, TS-690S,
    /// TS-850S and TS-940S.
    ///
    /// ```swift
    /// let channel = try await kenwood.getMemoryChannel(5)
    /// ```
    ///
    /// - Parameter number: Channel number in the radio's numbering.
    /// - Returns: The stored channel.
    /// - Throws: `RigError.commandFailed` for an empty channel;
    ///   `RigError.unsupportedOperation` on models without a content read;
    ///   `RigError.invalidParameter` for a number outside the model's list.
    public func getMemoryChannel(_ number: Int) async throws -> MemoryChannel {
        guard let channels = memoryContentChannels else { throw RigError.unsupportedOperation(Self.noContentAccess) }
        guard channels.contains(number) else {
            throw RigError.invalidParameter("Memory channel must be \(channels.lowerBound)...\(channels.upperBound)")
        }
        // TS-570D/S, TS-850S: tones numbered from 1 (see the file comment).
        guard let native = try await readChannelContents(number, legacyToneBase: usesTS570ChannelWrite ? 1 : 0) else {
            throw RigError.commandFailed("Memory channel \(number) is empty")
        }
        return try MemoryChannel(native: native)
    }

    /// Returns the number of memory channels.
    ///
    /// On models with a content read this is the size of Hamlib's channel list
    /// (300 on the TS-2000, 100 on the TS-450S, 10 on the TS-940S); elsewhere 100.
    ///
    /// - Returns: Memory channel count.
    public func getMemoryChannelCount() async throws -> Int {
        memoryContentChannels?.count ?? 100
    }

    /// Clears a memory channel.
    ///
    /// Kenwood CAT does not provide a direct memory-clear command.
    ///
    /// - Parameter number: The channel to clear.
    /// - Throws: `RigError.unsupportedOperation` always.
    public func clearMemoryChannel(_ number: Int) async throws {
        throw RigError.unsupportedOperation("Memory channel clear is not supported via Kenwood CAT protocol")
    }
}
