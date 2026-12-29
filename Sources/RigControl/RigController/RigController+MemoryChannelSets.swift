import Foundation

// MARK: - Batch memory-channel export and import
//
// Built only on the per-channel API (`getMemoryChannel`, `setMemoryChannel`,
// `clearMemoryChannel`), one channel at a time, so every radio whose
// `SupportsMemoryChannels` really stores channel contents gets it.
//
// Which backends do is decided before any I/O (`requireMemoryChannelContents`):
// Icom by its CI-V memory commands, the dummy radio always, and the backends
// whose support differs by model (Kenwood, Yaesu, Elecraft and the Kenwood
// handhelds) by what they report through `ReportsMemoryContentAccess`. Those
// read and write only through their ports of Hamlib's own `get_channel` /
// `set_channel`, and only on the models where Hamlib registers them. Any other
// conformer is refused, so a new backend must opt in once its channel read and
// write are real. Through v1.6.0 the Kenwood, Yaesu and Elecraft memory methods
// recalled a channel (`MCnnn;`) and read the VFO, which is why they were refused
// before.
//
// "Empty" is what the per-channel API says it is: every backend throws
// `RigError.commandFailed` for a blank channel (Icom `IcomCIVProtocol+MemoryContent.swift`
// and `+MemoryChannels.swift`; Kenwood `MR` frequency 0; Yaesu `?;`; the handhelds' `N`).
// A radio refusing the channel is also `commandFailed`, and the two cannot be told
// apart without matching message text, so an export skips both and lists them
// with their errors. A channel the library cannot read or represent
// (`unsupportedOperation` after the up-front check: newcat P8 DCS tone modes,
// an Icom tone type outside the CI-V manual) is skipped and listed too (owner
// decision 2026-12-28; through wave 7 it ended the export). Every other error
// (timeout, port error, garbled reply, disconnect, a number the radio cannot
// address) ends the operation and is thrown.

extension RigController {

    /// Reads memory channels `numbers` from the radio into a set.
    ///
    /// Channels are read one at a time with ``getMemoryChannel(_:)``. A channel
    /// whose read throws ``RigError/commandFailed(_:)`` (an empty channel, or
    /// one the radio refuses) or ``RigError/unsupportedOperation(_:)`` (it holds
    /// something this library cannot read or represent) is left out of the set
    /// and listed in ``MemoryExportReport/skipped`` with that error; the second
    /// kind is also in ``MemoryExportReport/unreadable``. Any other error stops
    /// the export and is thrown.
    ///
    /// Cancelling the task stops the export between channels; the channels read
    /// so far are returned, and the rest are listed in
    /// ``MemoryExportReport/notVisited``.
    ///
    /// Reading has side effects on Icom radios without a `1A 00` channel layout
    /// (every Icom but the IC-7600 and IC-7300MK2): each read selects the
    /// channel in memory mode, so the radio ends in VFO mode with the last
    /// channel selected. Those radios also report only frequency and mode.
    /// Kenwood and Yaesu radios read each channel without selecting it, on the
    /// models listed in <doc:MemoryChannelSets>.
    ///
    /// ```swift
    /// let export = try await rig.exportMemoryChannels(1...99) { progress in
    ///     print("read \(progress.completed) of \(progress.total)")
    /// }
    /// print("\(export.channelSet.count) channels, \(export.skipped.count) skipped")
    /// for failure in export.unreadable {
    ///     print("channel \(failure.number) not saved: \(failure.error.localizedDescription)")
    /// }
    /// try export.channelSet.jsonData().write(to: backupURL)
    /// ```
    ///
    /// - Parameters:
    ///   - numbers: Channel numbers to read, in the radio's own numbering.
    ///   - progress: Called after each channel, on the controller's actor; keep
    ///     it short.
    /// - Returns: The channels read and the channels skipped.
    /// - Throws:
    ///   - ``RigError/notConnected`` if not connected
    ///   - ``RigError/unsupportedOperation(_:)`` before any I/O if the radio
    ///     cannot read memory-channel contents
    ///   - any other error a channel read throws except `commandFailed` and
    ///     `unsupportedOperation` (for example ``RigError/timeout``,
    ///     ``RigError/notConnected`` or ``RigError/invalidParameter(_:)`` for a
    ///     number the radio cannot address)
    public func exportMemoryChannels(
        _ numbers: ClosedRange<Int>,
        progress: (@Sendable (MemoryTransferProgress) -> Void)? = nil
    ) async throws -> MemoryExportReport {
        try await requireMemoryChannelContents(reading: true, writing: false, clearing: false)

        var channelSet = MemoryChannelSet(radioName: radioName)
        var skipped: [MemoryChannelFailure] = []
        var completed = 0
        func report(notVisitedFrom first: Int?) -> MemoryExportReport {
            MemoryExportReport(channelSet: channelSet, skipped: skipped,
                               notVisited: first.map { Array($0...numbers.upperBound) } ?? [])
        }

        for number in numbers {
            if Task.isCancelled { return report(notVisitedFrom: number) }
            do {
                let channel = try await getMemoryChannel(number)
                // A backend answering with another channel is not reading by number.
                guard channel.number == number else { throw RigError.invalidResponse }
                channelSet.insert(channel)
            } catch is CancellationError {
                return report(notVisitedFrom: number)
            } catch RigError.commandFailed(let message) {
                skipped.append(MemoryChannelFailure(number: number, error: RigError.commandFailed(message)))
            } catch RigError.unsupportedOperation(let message) {
                // This one channel cannot be read or represented; the radio
                // as a whole was checked before any I/O. Owner decision
                // 2026-12-28: skip and report instead of aborting.
                skipped.append(MemoryChannelFailure(number: number, error: RigError.unsupportedOperation(message)))
            }
            completed += 1
            progress?(MemoryTransferProgress(completed: completed, total: numbers.count, channel: number))
        }
        return report(notVisitedFrom: nil)
    }

    /// Writes every channel in `channelSet` to the radio's memory, overwriting
    /// what those channels held.
    ///
    /// **This changes the radio's stored memory channels.** Channels are
    /// written one at a time, in ascending order, with ``setMemoryChannel(_:)``.
    /// Channels the set does not hold are left alone unless
    /// ``MemoryImportOptions/clearingUnlistedChannels`` names them, in which case
    /// they are erased after all writes have succeeded.
    ///
    /// A channel the radio will not take (it throws
    /// ``RigError/commandFailed(_:)``, ``RigError/unsupportedOperation(_:)``,
    /// ``RigError/invalidParameter(_:)``, ``RigError/frequencyOutOfRange(_:model:)``
    /// or ``RigError/modeNotSupported(_:frequency:)`` for it) is listed in
    /// ``MemoryImportReport/failed``; ``MemoryImportOptions/onFailure`` decides
    /// whether the import goes on. Any other error (timeout, port error,
    /// disconnect) stops the import and is thrown; channels written before it
    /// stay written, and `progress` has seen each of them.
    ///
    /// What a radio stores is what its ``setMemoryChannel(_:)`` stores: the
    /// IC-7600 and IC-7300MK2 take frequency, mode, DATA, filter, tone and name;
    /// other Icom radios take frequency and mode only and refuse a channel with
    /// any other field set. Kenwood and Yaesu radios store what their Hamlib
    /// `set_channel` record holds; see <doc:MemoryChannelSets>.
    ///
    /// Cancelling the task stops the import between channels; the report lists
    /// what was done and ``MemoryImportReport/wasCancelled`` is `true`.
    ///
    /// ```swift
    /// let set = try MemoryChannelSet(jsonData: Data(contentsOf: backupURL))
    /// let report = try await rig.importMemoryChannels(
    ///     set, options: MemoryImportOptions(onFailure: .continueAndReport))
    /// for failure in report.failed {
    ///     print("channel \(failure.number): \(failure.error.localizedDescription)")
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - channelSet: The channels to write. Its ``MemoryChannelSet/radioName``
    ///     is not checked against this radio.
    ///   - options: Failure policy and optional clearing of unlisted channels.
    ///   - progress: Called after each channel written, cleared or failed, on
    ///     the controller's actor; keep it short.
    /// - Returns: The channels written, cleared, failed and skipped.
    /// - Throws:
    ///   - ``RigError/notConnected`` if not connected
    ///   - ``RigError/unsupportedOperation(_:)`` before any I/O if the radio
    ///     cannot write memory channels (or clear them, when clearing is asked)
    ///   - any error a channel write or clear throws other than those above
    public func importMemoryChannels(
        _ channelSet: MemoryChannelSet,
        options: MemoryImportOptions = MemoryImportOptions(),
        progress: (@Sendable (MemoryTransferProgress) -> Void)? = nil
    ) async throws -> MemoryImportReport {
        let writes = channelSet.channels
        let clears = options.clearingUnlistedChannels.map { $0.filter { channelSet[$0] == nil } } ?? []
        try await requireMemoryChannelContents(reading: false, writing: !writes.isEmpty, clearing: !clears.isEmpty)

        enum Step { case write(MemoryChannel), clear(Int) }
        let steps = writes.map(Step.write) + clears.map(Step.clear)
        func number(_ step: Step) -> Int {
            switch step {
            case .write(let channel): channel.number
            case .clear(let number): number
            }
        }

        var written: [Int] = []
        var cleared: [Int] = []
        var failed: [MemoryChannelFailure] = []
        var wasCancelled = false
        var stoppedAt: Int?  // index of the first step not attempted

        for (index, step) in steps.enumerated() {
            if Task.isCancelled { wasCancelled = true; stoppedAt = index; break }
            // Erase nothing after a write failed: the radio already differs from the set.
            if case .clear = step, !failed.isEmpty { stoppedAt = index; break }
            var stop = false
            do {
                switch step {
                case .write(let channel):
                    try await setMemoryChannel(channel)
                    written.append(channel.number)
                case .clear(let number):
                    try await clearMemoryChannel(number)
                    cleared.append(number)
                }
            } catch is CancellationError {
                // Interrupted mid-channel: its state on the radio is unknown.
                failed.append(MemoryChannelFailure(number: number(step), error: CancellationError()))
                wasCancelled = true
                stop = true
            } catch let error as RigError where Self.isChannelRefusal(error) {
                failed.append(MemoryChannelFailure(number: number(step), error: error))
                stop = options.onFailure == .stop
            }
            progress?(MemoryTransferProgress(completed: index + 1, total: steps.count, channel: number(step)))
            if stop { stoppedAt = index + 1; break }
        }

        let skipped = stoppedAt.map { steps[$0...].map(number) } ?? []
        return MemoryImportReport(written: written, cleared: cleared, failed: failed,
                                  skipped: skipped, wasCancelled: wasCancelled)
    }

    // MARK: - Helpers

    /// Errors that say the radio will not take this one channel, as opposed to
    /// the link or the radio being in trouble.
    static func isChannelRefusal(_ error: RigError) -> Bool {
        switch error {
        case .commandFailed, .unsupportedOperation, .invalidParameter, .frequencyOutOfRange,
             .modeNotSupported, .transmitNotAllowed:
            return true
        case .notConnected, .unsupportedRadio, .timeout, .invalidResponse, .serialPortError, .busy:
            return false
        }
    }

    /// Throws before any I/O unless the connected backend reads, writes or
    /// clears (as asked) memory-channel contents by channel number. See the
    /// file comment for how backends are allowed.
    func requireMemoryChannelContents(reading: Bool, writing: Bool, clearing: Bool) async throws {
        guard connected else { throw RigError.notConnected }
        let memory = try requireTrait((any SupportsMemoryChannels).self, named: "Memory channel operations")
        switch proto {
        case is DummyCATProtocol:
            return
        case let backend as any ReportsMemoryContentAccess:
            let access = await backend.memoryContentAccess
            if reading, !access.read {
                throw RigError.unsupportedOperation("\(radioName) cannot read memory-channel contents over CAT")
            }
            if writing, !access.write {
                throw RigError.unsupportedOperation("\(radioName) cannot write memory-channel contents over CAT")
            }
            if clearing, !access.clear {
                throw RigError.unsupportedOperation("\(radioName) cannot clear memory channels over CAT")
            }
        case let icom as IcomCIVProtocol:
            let model = icom.radioModel.rawValue
            guard try await memory.getMemoryChannelCount() > 0 else {
                throw RigError.unsupportedOperation("\(model) has no memory channels reachable over CI-V")
            }
            // The same choice `IcomCIVProtocol.setMemoryChannel` makes: the
            // `1A 00` record, else VFO-to-memory (`09`), else no write at all.
            let operations = icom.capabilities.supportedVFOOperations
            if writing, IcomMemoryContentLayout.layout(for: icom.radioModel) == nil,
               !operations.contains(.vfoToMemory) {
                throw RigError.unsupportedOperation("\(model) has no CI-V memory write")
            }
            if clearing, !operations.contains(.memoryClear) {
                throw RigError.unsupportedOperation("\(model) has no CI-V memory clear")
            }
        default:
            throw RigError.unsupportedOperation(
                "\(radioName) cannot read or write memory-channel contents, so channels cannot be "
                + "exported or imported")
        }
    }
}
