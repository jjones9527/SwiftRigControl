import Foundation

/// A set of memory channels, keyed by channel number, that can be saved to and
/// loaded from a versioned JSON file.
///
/// A set is what ``RigController/exportMemoryChannels(_:progress:)`` reads from
/// a radio and what ``RigController/importMemoryChannels(_:options:progress:)``
/// writes to one. Holding at most one channel per number, it is also the unit
/// for comparing and combining channel lists: see ``diff(to:ignoring:)`` and
/// ``merging(_:onConflict:)``.
///
/// ```swift
/// // Back up channels 1...99, then restore them later.
/// let export = try await rig.exportMemoryChannels(1...99)
/// try export.channelSet.jsonData().write(to: backupURL)
///
/// let saved = try MemoryChannelSet(jsonData: Data(contentsOf: backupURL))
/// let report = try await rig.importMemoryChannels(saved)
/// print("wrote \(report.written.count) channels")
/// ```
///
/// ## File format
///
/// ``jsonData()`` writes a JSON object with sorted keys:
///
/// ```json
/// {
///   "channels" : [
///     { "frequency" : 14074000, "mode" : "USB", "name" : "20m FT8", "number" : 1 }
///   ],
///   "formatVersion" : 1,
///   "radioName" : "Icom IC-7600"
/// }
/// ```
///
/// Channel keys are `number`, `frequency` (Hz), `mode` (the ``Mode`` raw value),
/// and, only when set, `name`, `splitEnabled`, `txFrequency`, `toneFrequency`,
/// `toneSquelchFrequency`, `dcsCode`, `crossToneMode` (a ``CrossToneMode``
/// raw value such as `"toneToDCS"`), `duplexOffset`, `skipScan`, `lockout`,
/// `filterSelection`, `dataMode` and `powerLevel`. The file format is owned by
/// this type, not by ``MemoryChannel``'s own `Codable` conformance, so it stays
/// fixed even if `MemoryChannel` changes.
///
/// Decoding ignores keys it does not know, so files written by a later release
/// that only adds fields still load. ``formatVersion`` changes only for an
/// incompatible change; a file with a newer version, without a version, with
/// two channels of the same number, or with a mode or cross tone mode this release does not know
/// fails to decode with a `DecodingError`.
public struct MemoryChannelSet: Sendable, Equatable, Codable {

    /// The file-format version this release writes and the newest it reads.
    public static let formatVersion = 1

    /// Name of the radio the channels came from (for example
    /// ``RigController/radioName``), or `nil`. Informational only: import does
    /// not check it.
    public var radioName: String?

    /// Channels by number.
    private var storage: [Int: MemoryChannel]

    /// Creates a set from channels.
    ///
    /// If two channels share a number, the later one is kept.
    ///
    /// ```swift
    /// let set = MemoryChannelSet([
    ///     MemoryChannel(number: 1, frequency: 14_074_000, mode: .dataUSB, name: "20m FT8"),
    ///     MemoryChannel(number: 2, frequency: 7_074_000, mode: .dataUSB, name: "40m FT8"),
    /// ], radioName: "Icom IC-7600")
    /// ```
    ///
    /// - Parameters:
    ///   - channels: The channels to hold.
    ///   - radioName: Name of the source radio, or `nil`.
    public init(_ channels: [MemoryChannel] = [], radioName: String? = nil) {
        var storage: [Int: MemoryChannel] = [:]
        for channel in channels { storage[channel.number] = channel }
        self.storage = storage
        self.radioName = radioName
    }

    /// The channels, in ascending channel-number order.
    public var channels: [MemoryChannel] {
        storage.keys.sorted().compactMap { storage[$0] }
    }

    /// The channel numbers present, ascending.
    public var numbers: [Int] { storage.keys.sorted() }

    /// Number of channels in the set.
    public var count: Int { storage.count }

    /// Whether the set holds no channels.
    public var isEmpty: Bool { storage.isEmpty }

    /// The channel with `number`, or `nil` if the set has none.
    ///
    /// - Parameter number: Channel number.
    public subscript(number: Int) -> MemoryChannel? { storage[number] }

    /// Adds `channel`, replacing any channel with the same number.
    ///
    /// - Parameter channel: The channel to store.
    /// - Returns: The channel it replaced, or `nil`.
    @discardableResult
    public mutating func insert(_ channel: MemoryChannel) -> MemoryChannel? {
        storage.updateValue(channel, forKey: channel.number)
    }

    /// Removes the channel with `number`.
    ///
    /// - Parameter number: Channel number.
    /// - Returns: The removed channel, or `nil` if there was none.
    @discardableResult
    public mutating func removeChannel(_ number: Int) -> MemoryChannel? {
        storage.removeValue(forKey: number)
    }

    // MARK: - JSON

    /// Encodes the set as JSON in the canonical form: pretty-printed with
    /// sorted keys, so the same set always gives the same bytes.
    ///
    /// ```swift
    /// try set.jsonData().write(to: url)
    /// ```
    ///
    /// - Returns: UTF-8 JSON.
    /// - Throws: `EncodingError` if a value cannot be encoded (a non-finite tone).
    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Decodes a set written by ``jsonData()`` (or any JSON in the same format).
    ///
    /// ```swift
    /// let set = try MemoryChannelSet(jsonData: Data(contentsOf: url))
    /// ```
    ///
    /// - Parameter jsonData: UTF-8 JSON.
    /// - Throws: `DecodingError` if the data is not a set this release can read.
    public init(jsonData: Data) throws {
        self = try JSONDecoder().decode(MemoryChannelSet.self, from: jsonData)
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case formatVersion, radioName, channels
    }

    /// Decodes a set; see the type's "File format" section.
    ///
    /// - Parameter decoder: The decoder to read from.
    /// - Throws: `DecodingError` for a missing or newer format version, a
    ///   duplicate channel number, or an unknown mode.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Int.self, forKey: .formatVersion)
        guard (1...Self.formatVersion).contains(version) else {
            throw DecodingError.dataCorruptedError(
                forKey: .formatVersion, in: container,
                debugDescription: "Memory channel set format version \(version) is not supported "
                    + "(this release reads 1...\(Self.formatVersion))")
        }
        radioName = try container.decodeIfPresent(String.self, forKey: .radioName)
        let records = try container.decode([ChannelRecord].self, forKey: .channels)
        var storage: [Int: MemoryChannel] = [:]
        for record in records {
            guard storage.updateValue(record.channel, forKey: record.channel.number) == nil else {
                throw DecodingError.dataCorruptedError(
                    forKey: .channels, in: container,
                    debugDescription: "Memory channel \(record.channel.number) appears more than once")
            }
        }
        self.storage = storage
    }

    /// Encodes the set; see the type's "File format" section.
    ///
    /// - Parameter encoder: The encoder to write to.
    /// - Throws: `EncodingError` if a value cannot be encoded.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.formatVersion, forKey: .formatVersion)
        try container.encodeIfPresent(radioName, forKey: .radioName)
        try container.encode(channels.map(ChannelRecord.init), forKey: .channels)
    }
}

// MARK: - Channel record (the file's channel object)

extension MemoryChannelSet {

    /// One channel as the file stores it. Kept apart from `MemoryChannel`'s
    /// synthesized `Codable` (whose keys follow the property names, including
    /// the misspelt `toneSqelchFrequency`) so the file format cannot drift when
    /// that type changes.
    struct ChannelRecord: Codable {
        let channel: MemoryChannel

        init(_ channel: MemoryChannel) { self.channel = channel }

        private enum Keys: String, CodingKey {
            case number, frequency, mode, name, splitEnabled, txFrequency, toneFrequency
            case toneSquelchFrequency, dcsCode, crossToneMode, duplexOffset, skipScan, lockout
            case filterSelection, dataMode, powerLevel
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            let modeName = try c.decode(String.self, forKey: .mode)
            guard let mode = Mode(rawValue: modeName) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .mode, in: c, debugDescription: "Unknown mode \"\(modeName)\"")
            }
            channel = MemoryChannel(
                number: try c.decode(Int.self, forKey: .number),
                frequency: try c.decode(UInt64.self, forKey: .frequency),
                mode: mode,
                name: try c.decodeIfPresent(String.self, forKey: .name),
                splitEnabled: try c.decodeIfPresent(Bool.self, forKey: .splitEnabled),
                txFrequency: try c.decodeIfPresent(UInt64.self, forKey: .txFrequency),
                toneFrequency: try c.decodeIfPresent(Double.self, forKey: .toneFrequency),
                toneSqelchFrequency: try c.decodeIfPresent(Double.self, forKey: .toneSquelchFrequency),
                dcsCode: try c.decodeIfPresent(Int.self, forKey: .dcsCode),
                crossToneMode: try c.decodeIfPresent(CrossToneMode.self, forKey: .crossToneMode),
                duplexOffset: try c.decodeIfPresent(Int.self, forKey: .duplexOffset),
                skipScan: try c.decodeIfPresent(Bool.self, forKey: .skipScan),
                lockout: try c.decodeIfPresent(Bool.self, forKey: .lockout),
                filterSelection: try c.decodeIfPresent(Int.self, forKey: .filterSelection),
                dataMode: try c.decodeIfPresent(Bool.self, forKey: .dataMode),
                powerLevel: try c.decodeIfPresent(Int.self, forKey: .powerLevel)
            )
        }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: Keys.self)
            try c.encode(channel.number, forKey: .number)
            try c.encode(channel.frequency, forKey: .frequency)
            try c.encode(channel.mode.rawValue, forKey: .mode)
            try c.encodeIfPresent(channel.name, forKey: .name)
            try c.encodeIfPresent(channel.splitEnabled, forKey: .splitEnabled)
            try c.encodeIfPresent(channel.txFrequency, forKey: .txFrequency)
            try c.encodeIfPresent(channel.toneFrequency, forKey: .toneFrequency)
            try c.encodeIfPresent(channel.toneSqelchFrequency, forKey: .toneSquelchFrequency)
            try c.encodeIfPresent(channel.dcsCode, forKey: .dcsCode)
            try c.encodeIfPresent(channel.crossToneMode, forKey: .crossToneMode)
            try c.encodeIfPresent(channel.duplexOffset, forKey: .duplexOffset)
            try c.encodeIfPresent(channel.skipScan, forKey: .skipScan)
            try c.encodeIfPresent(channel.lockout, forKey: .lockout)
            try c.encodeIfPresent(channel.filterSelection, forKey: .filterSelection)
            try c.encodeIfPresent(channel.dataMode, forKey: .dataMode)
            try c.encodeIfPresent(channel.powerLevel, forKey: .powerLevel)
        }
    }
}
