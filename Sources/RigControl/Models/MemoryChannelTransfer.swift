import Foundation

// Value types for RigController's batch memory-channel export and import
// (`RigController+MemoryChannelSets.swift`).

/// How far a memory-channel export or import has got.
///
/// Passed to the `progress` callback of
/// ``RigController/exportMemoryChannels(_:progress:)`` and
/// ``RigController/importMemoryChannels(_:options:progress:)`` after each
/// channel, whatever its outcome.
public struct MemoryTransferProgress: Sendable, Equatable {
    /// Channels finished so far, including this one.
    public let completed: Int
    /// Channels the operation will visit in total.
    public let total: Int
    /// The channel just finished.
    public let channel: Int

    /// Creates a progress value.
    ///
    /// - Parameters:
    ///   - completed: Channels finished so far.
    ///   - total: Channels in the operation.
    ///   - channel: The channel just finished.
    public init(completed: Int, total: Int, channel: Int) {
        self.completed = completed
        self.total = total
        self.channel = channel
    }

    /// `completed / total`, from 0 to 1 (1 for an empty operation).
    public var fractionCompleted: Double {
        total == 0 ? 1 : Double(completed) / Double(total)
    }
}

/// A channel an export skipped or an import could not write or clear, with the
/// error the radio's memory API threw for it.
public struct MemoryChannelFailure: Sendable {
    /// The channel number.
    public let number: Int
    /// The error thrown for the channel, usually a ``RigError``.
    public let error: any Error

    /// Creates a failure record.
    ///
    /// - Parameters:
    ///   - number: The channel number.
    ///   - error: The error thrown for it.
    public init(number: Int, error: any Error) {
        self.number = number
        self.error = error
    }
}

/// The result of ``RigController/exportMemoryChannels(_:progress:)``.
public struct MemoryExportReport: Sendable {
    /// The channels read, tagged with the radio's name.
    public let channelSet: MemoryChannelSet
    /// Channels not in ``channelSet``, with the error reading them threw.
    /// Ascending.
    ///
    /// - ``RigError/commandFailed(_:)``: the channel is empty, or the radio
    ///   refused it.
    /// - ``RigError/unsupportedOperation(_:)``: the channel holds something
    ///   this library cannot read or represent (for example a Yaesu newcat
    ///   channel in a DCS tone mode, or an Icom tone type the radio's CI-V
    ///   manual does not list). These are also in ``unreadable``.
    public let skipped: [MemoryChannelFailure]
    /// Channels not visited because the task was cancelled. Ascending.
    public let notVisited: [Int]

    /// Whether the export stopped early because its task was cancelled.
    public var wasCancelled: Bool { !notVisited.isEmpty }

    /// The skipped channels that hold contents this library cannot read or
    /// represent (their read threw ``RigError/unsupportedOperation(_:)``), as
    /// opposed to empty channels. Ascending.
    ///
    /// ```swift
    /// let export = try await rig.exportMemoryChannels(1...99)
    /// for failure in export.unreadable {
    ///     print("channel \(failure.number) not saved: \(failure.error.localizedDescription)")
    /// }
    /// ```
    public var unreadable: [MemoryChannelFailure] {
        skipped.filter {
            if case RigError.unsupportedOperation = $0.error { return true }
            return false
        }
    }
}

/// How ``RigController/importMemoryChannels(_:options:progress:)`` handles a
/// channel the radio will not take, and whether it clears channels that are
/// not in the set.
public struct MemoryImportOptions: Sendable, Equatable {

    /// What to do after a channel fails.
    public enum FailurePolicy: Sendable, Equatable {
        /// Stop at the first failed channel and leave the rest untouched.
        case stop
        /// Record the failure and go on with the next channel.
        case continueAndReport
    }

    /// What to do after a channel fails. Default ``FailurePolicy/stop``.
    public var onFailure: FailurePolicy

    /// Channel numbers to **erase** when the set has no channel for them, or
    /// `nil` (the default) to leave every channel the set does not mention as
    /// it is.
    ///
    /// With `1...99`, importing a set holding channels 1 and 2 writes 1 and 2
    /// and then clears 3 through 99, so the radio's channels 1...99 end up
    /// exactly as the set. Clearing happens after every write has succeeded.
    public var clearingUnlistedChannels: ClosedRange<Int>?

    /// Creates import options.
    ///
    /// ```swift
    /// // Write what can be written, and make channels 1...99 match the file.
    /// let options = MemoryImportOptions(onFailure: .continueAndReport,
    ///                                   clearingUnlistedChannels: 1...99)
    /// ```
    ///
    /// - Parameters:
    ///   - onFailure: What to do after a channel fails (default `.stop`).
    ///   - clearingUnlistedChannels: Channels to erase when the set does not
    ///     hold them (default `nil`: erase nothing).
    public init(onFailure: FailurePolicy = .stop, clearingUnlistedChannels: ClosedRange<Int>? = nil) {
        self.onFailure = onFailure
        self.clearingUnlistedChannels = clearingUnlistedChannels
    }
}

/// The result of ``RigController/importMemoryChannels(_:options:progress:)``.
///
/// Every channel the import was asked to write or clear appears in exactly one
/// of ``written``, ``cleared``, ``failed`` and ``skipped``.
public struct MemoryImportReport: Sendable {
    /// Channels written, in the order written.
    public let written: [Int]
    /// Channels erased because the set did not hold them
    /// (``MemoryImportOptions/clearingUnlistedChannels``), in the order cleared.
    public let cleared: [Int]
    /// Channels the radio would not write or clear, with the error. A channel
    /// in the set failed to write; any other number failed to clear.
    public let failed: [MemoryChannelFailure]
    /// Channels not attempted because the import stopped first: after a failure
    /// under ``MemoryImportOptions/FailurePolicy/stop``, or on cancellation.
    public let skipped: [Int]
    /// Whether the import stopped early because its task was cancelled.
    public let wasCancelled: Bool

    /// Whether every channel was written or cleared as asked.
    public var isComplete: Bool { failed.isEmpty && skipped.isEmpty }
}
