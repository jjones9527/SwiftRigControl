import Testing
@testable import RigControl

/// `MemoryChannelSet.diff(to:ignoring:)` and `merging(_:onConflict:)`.
@Suite struct MemoryChannelSetDiffTests {

    static let a1 = MemoryChannel(number: 1, frequency: 14_074_000, mode: .usb, name: "FT8")
    static let a2 = MemoryChannel(number: 2, frequency: 7_074_000, mode: .usb)
    static let a3 = MemoryChannel(number: 3, frequency: 3_573_000, mode: .usb)
    static let b1 = MemoryChannel(number: 1, frequency: 14_074_000, mode: .usb, name: "FT8",
                                  filterSelection: 1)
    static let b2 = MemoryChannel(number: 2, frequency: 7_047_500, mode: .cw, name: "40 CW")
    static let b4 = MemoryChannel(number: 4, frequency: 10_136_000, mode: .usb)

    static let mine = MemoryChannelSet([a1, a2, a3], radioName: "mine")
    static let theirs = MemoryChannelSet([b1, b2, b4], radioName: "theirs")

    @Test func reportsAddedRemovedAndChangedFields() {
        let diff = Self.mine.diff(to: Self.theirs)
        #expect(diff.added == [Self.b4])
        #expect(diff.removed == [Self.a3])
        #expect(diff.changed.map(\.number) == [1, 2])
        #expect(diff.changed[0].fields == [.filterSelection])
        #expect(diff.changed[0].old == Self.a1)
        #expect(diff.changed[0].new == Self.b1)
        #expect(diff.changed[1].fields == [.frequency, .mode, .name])
        #expect(!diff.isEmpty)
    }

    @Test func ignoredFieldsDoNotCount() {
        let diff = Self.mine.diff(to: Self.theirs, ignoring: [.filterSelection])
        #expect(diff.changed.map(\.number) == [2])
        let none = Self.mine.diff(to: Self.theirs, ignoring: Set(MemoryChannelField.allCases))
        #expect(none.changed.isEmpty)
        #expect(none.added == [Self.b4])
        #expect(none.removed == [Self.a3])
    }

    @Test func equalSetsAndRadioNameDoNotDiffer() {
        var renamed = Self.mine
        renamed.radioName = "other"
        #expect(Self.mine.diff(to: renamed).isEmpty)
        #expect(MemoryChannelSet().diff(to: MemoryChannelSet()).isEmpty)
    }

    @Test func diffIsSymmetric() {
        let forward = Self.mine.diff(to: Self.theirs)
        let back = Self.theirs.diff(to: Self.mine)
        #expect(back.added == forward.removed)
        #expect(back.removed == forward.added)
        #expect(back.changed.map(\.fields) == forward.changed.map(\.fields))
    }

    /// Every field is compared: a channel differing in one field differs in it alone.
    @Test(arguments: MemoryChannelField.allCases)
    func everyFieldIsCompared(_ field: MemoryChannelField) {
        let base = MemoryChannel(number: 9, frequency: 1, mode: .usb)
        let other: MemoryChannel = switch field {
        case .frequency: MemoryChannel(number: 9, frequency: 2, mode: .usb)
        case .mode: MemoryChannel(number: 9, frequency: 1, mode: .lsb)
        case .name: MemoryChannel(number: 9, frequency: 1, mode: .usb, name: "x")
        case .splitEnabled: MemoryChannel(number: 9, frequency: 1, mode: .usb, splitEnabled: true)
        case .txFrequency: MemoryChannel(number: 9, frequency: 1, mode: .usb, txFrequency: 2)
        case .toneFrequency: MemoryChannel(number: 9, frequency: 1, mode: .usb, toneFrequency: 88.5)
        case .toneSquelchFrequency: MemoryChannel(number: 9, frequency: 1, mode: .usb, toneSqelchFrequency: 88.5)
        case .dcsCode: MemoryChannel(number: 9, frequency: 1, mode: .usb, dcsCode: 23)
        case .crossToneMode: MemoryChannel(number: 9, frequency: 1, mode: .usb, crossToneMode: .toneToTone)
        case .duplexOffset: MemoryChannel(number: 9, frequency: 1, mode: .usb, duplexOffset: 600_000)
        case .skipScan: MemoryChannel(number: 9, frequency: 1, mode: .usb, skipScan: true)
        case .lockout: MemoryChannel(number: 9, frequency: 1, mode: .usb, lockout: true)
        case .filterSelection: MemoryChannel(number: 9, frequency: 1, mode: .usb, filterSelection: 2)
        case .dataMode: MemoryChannel(number: 9, frequency: 1, mode: .usb, dataMode: true)
        case .powerLevel: MemoryChannel(number: 9, frequency: 1, mode: .usb, powerLevel: 10)
        }
        let diff = MemoryChannelSet([base]).diff(to: MemoryChannelSet([other]))
        #expect(diff.changed.map(\.fields) == [[field]])
    }

    @Test func mergeKeepExisting() {
        let merged = Self.mine.merging(Self.theirs, onConflict: .keepExisting)
        #expect(merged.channels == [Self.a1, Self.a2, Self.a3, Self.b4])
        #expect(merged.radioName == "mine")
    }

    @Test func mergePreferIncoming() {
        let merged = Self.mine.merging(Self.theirs, onConflict: .preferIncoming)
        #expect(merged.channels == [Self.b1, Self.b2, Self.a3, Self.b4])
        #expect(merged.radioName == "mine")
    }

    @Test func mergeWithEmptyAndSelf() {
        #expect(Self.mine.merging(MemoryChannelSet(), onConflict: .preferIncoming) == Self.mine)
        #expect(MemoryChannelSet().merging(Self.mine, onConflict: .keepExisting).channels == Self.mine.channels)
        #expect(Self.mine.merging(Self.mine, onConflict: .preferIncoming) == Self.mine)
    }

    /// After a `.preferIncoming` merge, nothing in the incoming set is missing or different.
    @Test func mergeResultContainsEverythingIncoming() {
        let merged = Self.mine.merging(Self.theirs, onConflict: .preferIncoming)
        let diff = Self.theirs.diff(to: merged)
        #expect(diff.removed.isEmpty)
        #expect(diff.changed.isEmpty)
        #expect(diff.added == [Self.a3])
    }
}
