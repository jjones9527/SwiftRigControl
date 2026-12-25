import Foundation

// MARK: - Spectrum scope streaming

extension RigController {

    /// Turns on the radio's spectrum-scope data output and returns the
    /// sweeps as they arrive.
    ///
    /// Each ``ScopeFrame`` is one complete sweep; the library reassembles
    /// the radio's divided data and drops a sweep with a missing piece. The
    /// stream keeps the 16 newest sweeps if you read more slowly than the
    /// radio sends. Rendering is up to you.
    ///
    /// ```swift
    /// let sweeps = try await rig.startSpectrumScope()
    /// Task {
    ///     for await sweep in sweeps where sweep.receiver == .main {
    ///         spectrum.update(sweep.amplitudes, maximum: sweep.maxAmplitude,
    ///                         from: sweep.lowEdgeHz, to: sweep.highEdgeHz)
    ///     }
    /// }
    /// // Later:
    /// try await rig.stopSpectrumScope()
    /// ```
    ///
    /// On Icom this sends `27 10 01` (scope on) where Hamlib declares
    /// `RIG_FUNC_SCOPE` for the model, then `27 11 01` (data output on), and
    /// reads the `27 00` frames between commands with the same reader as
    /// ``startUnsolicitedUpdates()``. Supported on the models Hamlib gives
    /// spectrum-scope caps: IC-7300, IC-7300MK2, IC-7610, IC-7760,
    /// IC-7850/7851, IC-905, IC-9700 and IC-R8600. Dual-scope radios send
    /// both receivers' sweeps when the radio shows both scopes.
    ///
    /// **IC-9700 over USB:** set the radio's CI-V USB baud rate to 115200
    /// and "CI-V USB Port" to "Unlink from [REMOTE]", and open the port at
    /// 115200. At 19200 the radio NAKs `27 11 01` and this throws
    /// ``RigError/commandFailed(_:)``. Measured on the bench IC-9700 on
    /// 2026-12-25: 4.1 sweeps/s over USB at 115200 (a sweep is 11 pieces,
    /// about 240 ms on the wire) against 29.5 over LAN.
    ///
    /// Calling it again ends the previous stream and returns a new one.
    /// Cancelling the task that reads the stream turns data output off, as
    /// ``stopSpectrumScope()`` does. ``disconnect()`` also turns it off.
    ///
    /// - Returns: The sweeps, until ``stopSpectrumScope()``, ``disconnect()``
    ///   or another call to this method.
    /// - Throws: ``RigError/notConnected`` before ``connect()``;
    ///   ``RigError/unsupportedOperation(_:)`` on radios without scope data
    ///   output, and on the IC-705, which this library flushes before every
    ///   command; ``RigError/commandFailed(_:)`` if the radio rejects a
    ///   command.
    public func startSpectrumScope() async throws -> AsyncStream<ScopeFrame> {
        guard connected else { throw RigError.notConnected }
        guard let icom = proto as? IcomCIVProtocol else {
            throw RigError.unsupportedOperation("Spectrum scope data is only read from Icom CI-V radios")
        }
        return try await icom.startSpectrumScope(keepRunning: idleReaderKeepRunning)
    }

    /// Turns the radio's spectrum-scope data output off and ends the stream
    /// from ``startSpectrumScope()``.
    ///
    /// The scope display stays on. On Icom this sends `27 11 00`. The stream
    /// ends even if the command fails.
    ///
    /// - Throws: ``RigError/notConnected`` before ``connect()``;
    ///   ``RigError/unsupportedOperation(_:)`` on radios without scope data
    ///   output; transport and ``RigError/commandFailed(_:)`` errors from the
    ///   command.
    public func stopSpectrumScope() async throws {
        guard connected else { throw RigError.notConnected }
        guard let icom = proto as? IcomCIVProtocol else {
            throw RigError.unsupportedOperation("Spectrum scope data is only read from Icom CI-V radios")
        }
        try await icom.stopSpectrumScope()
    }

    /// Whether a stream from ``startSpectrumScope()`` is open.
    public var isStreamingSpectrumScope: Bool {
        get async {
            guard let icom = proto as? IcomCIVProtocol else { return false }
            return await icom.isStreamingSpectrumScope
        }
    }
}
