import Foundation

extension RigController {

    /// Whether Hamlib's backend for this model provides `set_mem`
    /// (``selectMemoryChannel(_:vfo:)``) and this library speaks it.
    public var canSelectMemoryChannel: Bool {
        proto is any SupportsMemorySelection
            && (HamlibMemoryManifest.entries[radio.fullName]?.callbacks.contains(.setMem) ?? false)
    }

    /// Whether the radio can report its memory channel (Hamlib `get_mem`).
    public var canReadSelectedMemoryChannel: Bool {
        proto is any SupportsMemorySelection
            && (HamlibMemoryManifest.entries[radio.fullName]?.callbacks.contains(.getMem) ?? false)
    }

    /// Selects a memory channel, as rigctld `E`.
    ///
    /// ```swift
    /// try await rig.selectMemoryChannel(5)
    /// ```
    /// - Parameters:
    ///   - number: Channel number in the radio's own numbering.
    ///   - vfo: Receiver to act on for radios that have two; nil is the current one.
    /// - Throws: `RigError.unsupportedOperation` before any I/O when Hamlib has no
    ///   `set_mem` for the model, `RigError.invalidParameter` for a number the
    ///   wire format cannot carry, or a protocol error.
    public func selectMemoryChannel(_ number: Int, vfo: VFO? = nil) async throws {
        guard connected else { throw RigError.notConnected }
        guard canSelectMemoryChannel, let selection = proto as? any SupportsMemorySelection else {
            throw RigError.unsupportedOperation("Memory channel selection is not available on \(radio.fullName)")
        }
        try await selection.selectMemoryChannel(number, vfo: vfo)
        // The radio now shows the channel's frequency and mode.
        await invalidateFrequencyCache()
        await invalidateModeCache()
    }

    /// Reads the current memory channel number, as rigctld `e`.
    /// - Parameter vfo: Receiver to read for radios that have two; nil is the current one.
    /// - Returns: The channel number the radio reports.
    /// - Throws: `RigError.unsupportedOperation` before any I/O when Hamlib has no
    ///   `get_mem` for the model (every Icom), or a protocol error.
    public func selectedMemoryChannel(vfo: VFO? = nil) async throws -> Int {
        guard connected else { throw RigError.notConnected }
        guard canReadSelectedMemoryChannel, let selection = proto as? any SupportsMemorySelection else {
            throw RigError.unsupportedOperation("Reading the memory channel is not available on \(radio.fullName)")
        }
        return try await selection.selectedMemoryChannel(vfo: vfo)
    }
}
