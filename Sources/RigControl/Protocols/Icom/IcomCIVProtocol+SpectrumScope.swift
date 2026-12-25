import Foundation

// MARK: - Spectrum scope stream (`27 00` waveform data)
//
// Hamlib switches the scope with `RIG_FUNC_SCOPE` (`27 10`) and its data
// output with `RIG_FUNC_SPECTRUM` (`27 11`), each one status byte
// (`rigs/icom/icom.c:7415-7427`, Hamlib `ba5c3640c`), then decodes the
// pushed `27 00` frames in `icom_parse_spectrum_frame` (`icom.c:9467`) from
// its async reader. Here the frames are read by `receiveFrame` while a
// command runs and by the idle reader between commands, and reassembled by
// `IcomSpectrumScopeAssembler`.

extension IcomCIVProtocol {

    /// Turns the scope and its data output on and returns the sweeps.
    ///
    /// Starting again ends the previous stream. The idle reader runs while
    /// the stream does; `keepRunning` is passed to it.
    func startSpectrumScope(
        keepRunning: @escaping @Sendable () async -> Bool
    ) async throws -> AsyncStream<ScopeFrame> {
        guard let caps = IcomSpectrumScopeCaps.forModel(radioModel) else {
            throw RigError.unsupportedOperation("\(radioModel.rawValue) has no spectrum scope data output")
        }
        try requireIdleReading()

        endScopeStream()
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(
            of: ScopeFrame.self, bufferingPolicy: .bufferingNewest(16))
        continuation.onTermination = { [weak self] _ in
            Task { await self?.scopeStreamTerminated(id) }
        }
        // Ready before the commands, so sweeps that arrive with their
        // replies are kept.
        asyncReception.scopeContinuation = continuation
        asyncReception.scopeStreamID = id
        asyncReception.scopeAssembler = IcomSpectrumScopeAssembler(caps: caps)

        do {
            try await withCATTransaction {
                if caps.switchesScope {
                    try await sendScopeCommand(0x10, on: true, what: "scope on")
                }
                try await sendScopeCommand(0x11, on: true, what: "scope data output on")
            }
            try startIdleReader(for: .spectrumScope, keepRunning: keepRunning)
        } catch {
            endScopeStream()
            throw error
        }
        return stream
    }

    /// Turns scope data output off (`27 11 00`) and ends the stream. The
    /// scope itself stays on: it is the operator's display.
    func stopSpectrumScope() async throws {
        guard IcomSpectrumScopeCaps.forModel(radioModel) != nil else {
            throw RigError.unsupportedOperation("\(radioModel.rawValue) has no spectrum scope data output")
        }
        defer { endScopeStream() }
        try await withCATTransaction {
            try await sendScopeCommand(0x11, on: false, what: "scope data output off")
        }
    }

    /// Whether a scope stream is open.
    var isStreamingSpectrumScope: Bool { asyncReception.scopeContinuation != nil }

    /// Before the transport closes: turns scope output off if it is
    /// streaming (errors ignored) and ends the stream.
    func endSpectrumScopeForDisconnect() async {
        if isStreamingSpectrumScope {
            try? await stopSpectrumScope()
        }
        endScopeStream()
    }

    /// Feeds a `27 00` frame to the open stream; ignored when none is open.
    func ingestScopeData(_ frame: CIVFrame) {
        guard let continuation = asyncReception.scopeContinuation,
              var assembler = asyncReception.scopeAssembler else { return }
        // `CIVFrame.parse` leaves `S_SCP_DAT` (00) as the first data byte.
        let body = frame.command.count >= 2 ? frame.data : Array(frame.data.dropFirst())
        let sweep = assembler.ingest(body)
        asyncReception.scopeAssembler = assembler
        if let sweep { continuation.yield(sweep) }
    }

    private func endScopeStream() {
        let continuation = asyncReception.scopeContinuation
        asyncReception.scopeContinuation = nil
        asyncReception.scopeStreamID = nil
        asyncReception.scopeAssembler = nil
        stopIdleReader(for: .spectrumScope)
        continuation?.finish()
    }

    /// The app stopped reading the stream (its task was cancelled): turn
    /// output off so the radio stops sending sweeps nobody reads.
    private func scopeStreamTerminated(_ id: UUID) async {
        guard asyncReception.scopeStreamID == id else { return }
        endScopeStream()
        guard await transport.isOpen else { return }
        try? await withCATTransaction {
            try await sendScopeCommand(0x11, on: false, what: "scope data output off")
        }
    }

    private func sendScopeCommand(_ subcommand: UInt8, on: Bool, what: String) async throws {
        try await sendFrame(CIVFrame(to: civAddress, command: [0x27, subcommand], data: [on ? 0x01 : 0x00]))
        let response = try await receiveFrame()
        guard response.isAck else {
            throw RigError.commandFailed("Radio rejected \(what)")
        }
    }
}
