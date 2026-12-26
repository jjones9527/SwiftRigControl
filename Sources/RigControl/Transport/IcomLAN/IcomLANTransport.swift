import Foundation

/// A ``SerialTransport`` that carries CI-V over an Icom radio's built-in
/// network server (the RS-BA1 / LAN UDP protocol).
///
/// The CI-V command layer, ``IcomCIVProtocol``, runs unchanged: this transport
/// hands it one complete `FE FE ... FD` frame per ``readUntil(terminator:timeout:)``,
/// exactly what a serial port would, and the radio's echo of each command is
/// removed on the way in. CAT only: audio and I/Q streaming are not carried.
///
/// Supported radios (the six Hamlib has network models for): IC-705,
/// IC-7300MK2, IC-7610, IC-7760, IC-905 and IC-9700.
///
/// > Verification: **not hardware-verified.** The session is tested against a
/// > fake radio built from Hamlib's `rigs/icom/network_*` behaviour and its
/// > own mock; Hamlib itself lists the IC-905, IC-7760 and IC-7300MK2 as
/// > untested over the network. Only one client can hold a radio at a time, and
/// > a failed connect leaves it busy for about 20 seconds.
///
/// ```swift
/// let lan = try IcomLANConfiguration(host: "192.168.1.50", username: "user", password: "secret")
/// let transport = try IcomLANTransport(configuration: lan, for: .Icom.ic9700())
/// let rig = try RigController(radio: .Icom.ic9700(), transport: transport)
/// try await rig.connect()
/// ```
///
/// Sandboxed apps need the `com.apple.security.network.client` entitlement,
/// and macOS asks the user for Local Network access on first use.
public actor IcomLANTransport: SerialTransport {
    let session: IcomLANSession
    private var open_ = false
    /// Frames the protocol layer has asked for beyond one packet's worth.
    private var pending: [UInt8] = []

    /// Creates a transport for one of the six LAN-capable Icom radios.
    ///
    /// - Parameters:
    ///   - configuration: Address, credentials and radio selection.
    ///   - radio: The radio definition you will pass to ``RigController``; its
    ///     model name is the name the server must advertise and its CI-V
    ///     address must match the radio's.
    /// - Throws: ``IcomLANError/unsupportedRadio(_:)`` for any other radio.
    public init(configuration: IcomLANConfiguration, for radio: RadioDefinition) throws {
        try self.init(configuration: configuration, for: radio, timing: IcomLANTiming())
    }

    init(configuration: IcomLANConfiguration, for radio: RadioDefinition, timing: IcomLANTiming) throws {
        guard radio.manufacturer == .icom, let address = radio.civAddress,
              IcomLANTransport.supportedModels.contains(radio.model) else {
            throw IcomLANError.unsupportedRadio(radio.model)
        }
        session = IcomLANSession(
            configuration: configuration, expectedRadioName: radio.model, configuredCIVAddress: address,
            timing: timing)
    }

    /// The model names Hamlib has network backends for.
    static let supportedModels: Set<String> = ["IC-705", "IC-7300MK2", "IC-7610", "IC-7760", "IC-905", "IC-9700"]

    /// What the radio advertised, once connected.
    public var advertisedRadioName: String? {
        get async { await session.radio?.name }
    }

    /// Why the session was last declared lost, or `nil` while it is healthy.
    ///
    /// With ``IcomLANConfiguration/autoReconnect`` on, this stays set until the
    /// background reconnect succeeds; with it off it stays set (silence can
    /// clear it if the radio is heard again). Calls fail with
    /// ``IcomLANError/sessionLost(reason:)`` when the radio ended the session
    /// or a reconnect is under way, and otherwise time out.
    public var lossReason: IcomLANError.LossReason? {
        get async {
            switch await session.state {
            case .lost(let reason), .reconnecting(let reason): return reason
            default: return nil
            }
        }
    }

    // MARK: SerialTransport

    public var isOpen: Bool { open_ }

    private var opening = false
    private var closedWhileOpening = false

    /// Connects: login, token, radio selection and the CI-V stream.
    ///
    /// - Throws: ``IcomLANError`` describing which step failed.
    public func open() async throws {
        guard !open_, !opening else { return }
        opening = true
        closedWhileOpening = false
        defer { opening = false }
        try await session.connect()
        // `close()` during the handshake: do not come up open afterwards.
        if closedWhileOpening {
            await session.disconnect()
            throw RigError.notConnected
        }
        open_ = true
    }

    /// Closes the session. During ``open()`` it ends the handshake, and
    /// `open()` throws ``RigError/notConnected``.
    public func close() async {
        if opening {
            closedWhileOpening = true
            await session.disconnect()
            return
        }
        guard open_ else { return }
        open_ = false
        pending.removeAll()
        await session.disconnect()
    }

    /// Sends one CI-V frame. The protocol layer writes whole frames.
    public func write(_ data: Data) async throws {
        guard open_ else { throw RigError.notConnected }
        try await session.sendFrame(Array(data))
    }

    public func read(timeout: TimeInterval) async throws -> Data {
        guard open_ else { throw RigError.notConnected }
        if !pending.isEmpty {
            defer { pending.removeAll() }
            return Data(pending)
        }
        return Data(try await nextFrame(timeout: timeout))
    }

    /// Returns the next whole CI-V frame. Every UDP packet carries exactly one
    /// frame ending in `FD`, so the terminator is only checked.
    ///
    /// One reader at a time: a second read started while one is waiting fails
    /// at once with ``RigError/timeout``. `IcomCIVProtocol` serialises its
    /// transactions, so this only matters to callers using the transport
    /// directly.
    public func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        try await readUntil(terminator: terminator, orAnyOf: [], timeout: timeout)
    }

    /// Returns the next CI-V frame, ending it at `terminator` or at the first
    /// byte in `alternates` (the CI-V collision byte `FC`), as the serial and
    /// TCP transports do; the rest waits for the next read.
    ///
    /// A collision jam needs a shared CI-V wire: over LAN the radio's server
    /// relays whole frames, one per packet, and Hamlib's network session has
    /// no `FC` handling (`rigs/icom/network_session.c:1213-1252` at
    /// `ba5c3640c`), so an `FC` should not arrive here. The alternates are
    /// honoured anyway so every transport frames bytes the same way.
    ///
    /// - Parameters:
    ///   - terminator: The byte that ends a frame (`FD`).
    ///   - alternates: Further bytes that end the frame early.
    ///   - timeout: Maximum time to wait in seconds.
    /// - Returns: The bytes up to and including the first ending byte, or the
    ///   whole frame when it has none.
    /// - Throws: ``RigError/timeout`` when no frame arrives in time;
    ///   ``RigError/notConnected`` when the transport is closed.
    public func readUntil(
        terminator: UInt8, orAnyOf alternates: Set<UInt8>, timeout: TimeInterval
    ) async throws -> Data {
        guard open_ else { throw RigError.notConnected }
        let frame = pending.isEmpty ? try await nextFrame(timeout: timeout) : pending
        pending.removeAll()
        // Keep what follows the ending byte for the next call, as a byte stream would.
        guard let end = frame.firstIndex(where: { $0 == terminator || alternates.contains($0) }) else {
            return Data(frame)
        }
        if end + 1 < frame.count { pending = Array(frame[(end + 1)...]) }
        return Data(frame[...end])
    }

    /// Discards frames the radio sent that nobody asked for.
    public func flush() async throws {
        pending.removeAll()
        await session.discardFrames()
    }

    /// No modem control lines over the network.
    public func setDTR(_ enabled: Bool) async throws {}

    /// No modem control lines over the network.
    public func setRTS(_ enabled: Bool) async throws {}

    /// Waits for the next frame. Outside a CAT transaction (the Icom idle
    /// reader's read) cancelling the task ends the wait with
    /// `CancellationError`, so a queued unkey does not wait it out
    /// (`CATTransactionGate.onUnkeyQueued`); a frame arriving later is kept
    /// for the next read. Inside a transaction the read runs to completion,
    /// as `CATTransactionGate.pause` does.
    private func nextFrame(timeout: TimeInterval) async throws -> [UInt8] {
        try await session.requireConnected()
        let cancellable = !CATTransactionGate.inTransaction
        if let frame = await session.nextFrame(timeout: .seconds(timeout), cancellable: cancellable) {
            return frame
        }
        if cancellable, Task.isCancelled { throw CancellationError() }
        // Nil means a timeout, or the session ended while we waited.
        try await session.requireConnected()
        throw RigError.timeout
    }
}
