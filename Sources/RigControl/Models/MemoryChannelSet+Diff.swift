import Foundation

// MARK: - Fields

/// A stored field of a ``MemoryChannel`` other than its number, as compared by
/// ``MemoryChannelSet/diff(to:ignoring:)``.
///
/// Raw values are the channel keys of the ``MemoryChannelSet`` file format.
public enum MemoryChannelField: String, Sendable, Hashable, CaseIterable, Codable {
    /// ``MemoryChannel/frequency``
    case frequency
    /// ``MemoryChannel/mode``
    case mode
    /// ``MemoryChannel/name``
    case name
    /// ``MemoryChannel/splitEnabled``
    case splitEnabled
    /// ``MemoryChannel/txFrequency``
    case txFrequency
    /// ``MemoryChannel/toneFrequency``
    case toneFrequency
    /// ``MemoryChannel/toneSqelchFrequency``
    case toneSquelchFrequency
    /// ``MemoryChannel/dcsCode``
    case dcsCode
    /// ``MemoryChannel/crossToneMode``
    case crossToneMode
    /// ``MemoryChannel/duplexOffset``
    case duplexOffset
    /// ``MemoryChannel/skipScan``
    case skipScan
    /// ``MemoryChannel/lockout``
    case lockout
    /// ``MemoryChannel/filterSelection``
    case filterSelection
    /// ``MemoryChannel/dataMode``
    case dataMode
    /// ``MemoryChannel/powerLevel``
    case powerLevel

    /// Whether `a` and `b` hold the same value for this field. `nil` (not set)
    /// differs from every set value.
    func isEqual(_ a: MemoryChannel, _ b: MemoryChannel) -> Bool {
        switch self {
        case .frequency: a.frequency == b.frequency
        case .mode: a.mode == b.mode
        case .name: a.name == b.name
        case .splitEnabled: a.splitEnabled == b.splitEnabled
        case .txFrequency: a.txFrequency == b.txFrequency
        case .toneFrequency: a.toneFrequency == b.toneFrequency
        case .toneSquelchFrequency: a.toneSqelchFrequency == b.toneSqelchFrequency
        case .dcsCode: a.dcsCode == b.dcsCode
        case .crossToneMode: a.crossToneMode == b.crossToneMode
        case .duplexOffset: a.duplexOffset == b.duplexOffset
        case .skipScan: a.skipScan == b.skipScan
        case .lockout: a.lockout == b.lockout
        case .filterSelection: a.filterSelection == b.filterSelection
        case .dataMode: a.dataMode == b.dataMode
        case .powerLevel: a.powerLevel == b.powerLevel
        }
    }
}

// MARK: - Diff

/// What changes between two ``MemoryChannelSet``s, by channel number.
///
/// Produced by ``MemoryChannelSet/diff(to:ignoring:)``. Every list is in
/// ascending channel-number order.
public struct MemoryChannelSetDiff: Sendable, Equatable {

    /// A channel number present in both sets with different contents.
    public struct Change: Sendable, Equatable {
        /// The channel number.
        public let number: Int
        /// The channel in the original set.
        public let old: MemoryChannel
        /// The channel in the other set.
        public let new: MemoryChannel
        /// The compared fields that differ, in `MemoryChannelField.allCases` order.
        public let fields: [MemoryChannelField]
    }

    /// Channels only in the other set.
    public let added: [MemoryChannel]
    /// Channels only in the original set.
    public let removed: [MemoryChannel]
    /// Channels in both sets whose compared fields differ.
    public let changed: [Change]

    /// Whether the two sets hold the same channels (for the compared fields).
    public var isEmpty: Bool { added.isEmpty && removed.isEmpty && changed.isEmpty }
}

extension MemoryChannelSet {

    /// Compares this set with `other`, channel number by channel number.
    ///
    /// A number only in `other` is *added*, one only in this set is *removed*,
    /// and one in both whose fields differ is *changed*. Fields in `ignoring`
    /// are not compared. The radio names are not compared.
    ///
    /// Radios normalise what they store, so a set written and read back can
    /// differ from the original in fields the radio fills in or drops (the
    /// IC-7600, for example, reads back filter 1 for a channel written without
    /// one, and other Icom radios keep only frequency and mode). Ignore those
    /// fields to compare only what matters:
    ///
    /// ```swift
    /// let before = try MemoryChannelSet(jsonData: Data(contentsOf: backupURL))
    /// let now = try await rig.exportMemoryChannels(1...99).channelSet
    /// let diff = before.diff(to: now, ignoring: [.filterSelection])
    /// for change in diff.changed {
    ///     print("channel \(change.number): \(change.fields.map(\.rawValue))")
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - other: The set to compare against (the "new" side).
    ///   - ignoring: Fields not to compare.
    /// - Returns: The added, removed and changed channels.
    public func diff(to other: MemoryChannelSet, ignoring: Set<MemoryChannelField> = []) -> MemoryChannelSetDiff {
        let compared = MemoryChannelField.allCases.filter { !ignoring.contains($0) }
        var added: [MemoryChannel] = []
        var removed: [MemoryChannel] = []
        var changed: [MemoryChannelSetDiff.Change] = []
        for number in Set(numbers).union(other.numbers).sorted() {
            switch (self[number], other[number]) {
            case (nil, let new?):
                added.append(new)
            case (let old?, nil):
                removed.append(old)
            case (let old?, let new?):
                let fields = compared.filter { !$0.isEqual(old, new) }
                if !fields.isEmpty {
                    changed.append(.init(number: number, old: old, new: new, fields: fields))
                }
            case (nil, nil):
                break
            }
        }
        return MemoryChannelSetDiff(added: added, removed: removed, changed: changed)
    }
}

// MARK: - Merge

extension MemoryChannelSet {

    /// Which channel wins when two sets being merged hold different channels
    /// under the same number.
    public enum ConflictPolicy: Sendable, Equatable {
        /// Keep the channel already in the receiving set.
        case keepExisting
        /// Take the channel from the incoming set.
        case preferIncoming
    }

    /// Returns the union of this set and `incoming`, resolving channel numbers
    /// present in both with `policy`.
    ///
    /// Channel numbers in only one of the sets are always kept. The result
    /// keeps this set's ``radioName``. To see the conflicts before choosing a
    /// policy, look at `diff(to: incoming).changed`.
    ///
    /// ```swift
    /// // Add a club's repeater list to my channels without touching mine.
    /// let combined = mine.merging(clubList, onConflict: .keepExisting)
    /// ```
    ///
    /// - Parameters:
    ///   - incoming: The set to merge in.
    ///   - policy: Which channel to keep for a number in both sets.
    /// - Returns: The merged set.
    public func merging(_ incoming: MemoryChannelSet, onConflict policy: ConflictPolicy) -> MemoryChannelSet {
        var merged = self
        for channel in incoming.channels {
            if merged[channel.number] == nil || policy == .preferIncoming {
                merged.insert(channel)
            }
        }
        return merged
    }
}
