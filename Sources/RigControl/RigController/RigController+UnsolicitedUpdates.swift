import Foundation

// MARK: - Unsolicited updates (Icom CI-V transceive between commands)

extension RigController {

    /// Starts reading the frames the radio sends on its own between
    /// commands, and publishes them on ``events``.
    ///
    /// With CI-V transceive on, an Icom radio reports front-panel changes
    /// (frequency, mode, PTT) as they happen. Without this call the library
    /// decodes those reports only while a command is waiting for its reply,
    /// so an app that sends nothing sees nothing. While listening, a
    /// background reader takes turns with your commands on the port: it
    /// never queues ahead of one, and a command or unkey waits at most one
    /// 20 ms read for it.
    ///
    /// This does not change the radio's settings. Turn CI-V transceive on
    /// yourself if it is off:
    ///
    /// ```swift
    /// try await rig.setFunction(.civTransceive, enabled: true)
    /// try await rig.startUnsolicitedUpdates()
    /// for await event in rig.events {
    ///     if case .frequencyChanged(_, let hz) = event { dial.hz = hz }
    /// }
    /// ```
    ///
    /// Transceive reports carry no VFO; events name the VFO last selected
    /// through the controller, and the cached frequency and mode are
    /// dropped. Listening stops on ``disconnect()``. Calling this while
    /// listening does nothing.
    ///
    /// Equivalent to Hamlib's `async` option (`--set-conf=async=1`).
    ///
    /// - Throws: ``RigError/notConnected`` before ``connect()``;
    ///   ``RigError/unsupportedOperation(_:)`` on radios other than Icom
    ///   CI-V, and on the IC-7100 and IC-705, which this library flushes
    ///   before every command (the flush would discard the reports).
    public func startUnsolicitedUpdates() async throws {
        guard connected else { throw RigError.notConnected }
        guard let icom = proto as? IcomCIVProtocol else {
            throw RigError.unsupportedOperation("Unsolicited updates are only read from Icom CI-V radios")
        }
        try await icom.startIdleReader(for: .unsolicitedUpdates, keepRunning: idleReaderKeepRunning)
    }

    /// Stops reading between commands. Idempotent.
    ///
    /// Reports that arrive while a command is waiting for its reply are
    /// still published, as before ``startUnsolicitedUpdates()``. The radio's
    /// CI-V transceive setting is left as it is.
    public func stopUnsolicitedUpdates() async {
        guard let icom = proto as? IcomCIVProtocol else { return }
        await icom.stopIdleReader(for: .unsolicitedUpdates)
    }

    /// Whether ``startUnsolicitedUpdates()`` is in effect.
    public var isListeningForUnsolicitedUpdates: Bool {
        get async {
            guard let icom = proto as? IcomCIVProtocol else { return false }
            return await icom.isIdleReading(for: .unsolicitedUpdates)
        }
    }

    /// Keeps the idle reader alive while this controller exists and is
    /// connected. It holds the controller weakly.
    internal nonisolated var idleReaderKeepRunning: @Sendable () async -> Bool {
        { [weak self] in await self?.connected ?? false }
    }
}
