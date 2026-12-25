import Foundation

/// Which memory-channel content operations a backend performs for the
/// connected model.
///
/// Backends whose ``SupportsMemoryChannels`` covers some models of a family and
/// not others (Kenwood, Yaesu, Elecraft, the Kenwood handhelds) report it here,
/// so ``RigController/exportMemoryChannels(_:progress:)`` and
/// ``RigController/importMemoryChannels(_:options:progress:)`` can refuse before
/// any I/O. Internal: not part of ``CATProtocol``.
struct MemoryContentAccess: Sendable, Equatable {
    /// `getMemoryChannel(n)` reads channel `n`'s stored contents.
    var read = false
    /// `setMemoryChannel` stores the channel's contents.
    var write = false
    /// `clearMemoryChannel` erases a channel.
    var clear = false

    /// No content access: the backend's memory methods throw.
    static let none = MemoryContentAccess()
}

/// A ``SupportsMemoryChannels`` backend that reports per model which content
/// operations it performs (see ``MemoryContentAccess``).
protocol ReportsMemoryContentAccess: SupportsMemoryChannels {
    /// The content operations the connected model performs.
    var memoryContentAccess: MemoryContentAccess { get async }
}
