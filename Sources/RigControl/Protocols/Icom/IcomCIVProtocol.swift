import Foundation

/// Actor implementing the Icom CI-V protocol for radio control.
///
/// The CI-V (Computer Interface V) protocol is used by Icom transceivers for CAT control.
/// This implementation supports frequency, mode, PTT, VFO, and power control operations.
///
/// ## Architecture
/// Uses the CIVCommandSet protocol for radio-specific command formatting, allowing
/// clean separation between transport/framing logic and radio-specific quirks.
/// Public command calls serialize complete wire sequences, including VFO
/// selection, mode/DATA flag updates, and antenna option preservation.
public actor IcomCIVProtocol:
    CATProtocol,
    SupportsPower,
    SupportsSplit,
    SupportsSignalStrength,
    SupportsRIT,
    SupportsXIT,
    SupportsAGC,
    SupportsNoiseBlanker,
    SupportsNoiseReduction,
    SupportsNoiseReductionLevel,
    SupportsIFFilter,
    SupportsAFGain,
    SupportsRFGain,
    SupportsSquelch,
    SupportsPreamp,
    SupportsAttenuator,
    SupportsRemotePowerState,
    SupportsMemoryChannels,
    SupportsTXMeters,
    SupportsCWKeyer,
    SupportsSendCW,
    SupportsScanning,
    SupportsAntenna,
    SupportsVFOOperations,
    SupportsFunctions,
    SupportsMicGain,
    SupportsCompressorLevel,
    SupportsMonitorGain,
    SupportsVOXGain,
    SupportsVOXDelay,
    SupportsIFShift
{
    internal enum AsyncState: Sendable, Equatable {
        case frequency(vfo: VFO, hz: UInt64)
        case mode(vfo: VFO, mode: Mode)
        case ptt(enabled: Bool)
    }

    /// The serial transport for communication
    public let transport: any SerialTransport

    /// The CI-V address of the radio (user-configurable, used for bus routing only)
    internal let civAddress: UInt8

    /// The radio model (determines command set, independent of CI-V address)
    public let radioModel: IcomRadioModel

    /// The capabilities of this radio
    public let capabilities: RigCapabilities

    /// Radio-specific command set for formatting CI-V commands
    internal let commandSet: any CIVCommandSet

    /// Default timeout for radio responses
    internal let responseTimeout: TimeInterval = 1.0

    /// Holds each public command sequence across serial suspension points.
    /// All model-specific helpers share the same gate as the common API.
    let transactionGate = CATTransactionGate()

    /// Set when the radio NAKs `0x26` on a radio whose command set uses
    /// it. Mode commands then fall back to `0x06` + `0x1A 0x06` until
    /// the next `connect()`, as Hamlib does after a failed `0x26`
    /// (`x26cmdfails`, `icom.c:2268-2271`, `2604-2609`).
    internal var selectedVFOModeCommandRejected = false

    /// Set when the radio NAKs the `0x1A 0x03` filter-width read. The
    /// passband then falls back to the nominal width until the next
    /// `connect()`, as Hamlib's `no_1a_03_cmd` does (`icom.c:1997-2003`).
    internal var dspFilterWidthCommandRejected = false

    /// The VFO last chosen with the public `selectVFO` (or `selectBand` /
    /// `selectBandVFO`), which Hamlib calls the current VFO; `.a` after
    /// `connect`. On radios whose frequency goes through `0x25` it
    /// decides whether `.a` / `.b` is the selected (`0x00`) or unselected
    /// (`0x01`) VFO, as `icom_get_vfo_number_x25x26` does
    /// (`icom.c:10457-10516`, Hamlib `8e7062d`). Selections made inside a
    /// read or write (e.g. `getFrequency(vfo: .sub)`) do not change it:
    /// those select this VFO again afterwards, as Hamlib does
    /// (`withVFOSelected`, `IcomCIVProtocol+VFORestore.swift`).
    /// On the models that read `07 D2` at connect it is the reading.
    internal var currentVFO: VFO = .a

    /// The selection `07 D2` reported at the last `connect`, or `nil` when
    /// the model has no readback or the read failed
    /// (`IcomCIVProtocol+SelectedVFORead.swift`).
    internal var selectionReadAtConnect: VFO?

    /// Receives unsolicited CI-V state changes observed while a CAT
    /// transaction is reading the bus. The controller installs this when it
    /// connects so async transceive frames update its cache and event stream.
    /// It runs while the wire transaction is held: callbacks decode/cache state
    /// rather than starting another gated CAT operation.
    private var asyncFrameHandler: (@Sendable (CIVFrame) async -> Void)?

    /// The last frame `sendFrame` wrote, kept so a CI-V bus collision can resend it.
    private var lastSentFrame: CIVFrame?

    /// Pause before resending after a collision. Hamlib sleeps 500 ms
    /// (`frame.c:387-388` at `ba5c3640c`); tests shorten it.
    internal var collisionRetryDelay: Duration = .milliseconds(500)

    /// Resends allowed per receive after a collision (`collision_retry++ < 20`, `frame.c:383` at `ba5c3640c`).
    internal static let collisionRetryBudget = 20

    /// Test hook: replaces the 500 ms collision pause.
    internal func setCollisionRetryDelay(_ delay: Duration) { collisionRetryDelay = delay }

    /// Whether the link echoed the most recent command that should have been
    /// echoed: `true` after an echo, `false` after a reply that came without
    /// one (an ID-51 on its USB cable, an IC-7300 with "CI-V USB Echo Back"
    /// off, Icom LAN), `nil` until a command has been answered. Only a `true`
    /// link resends after a collision; see `receiveFrame`.
    internal private(set) var linkEchoes: Bool?

    /// Whether the echo of `lastSentFrame` has been read.
    private var echoSeenForLastSend = false

    /// Initializes a new Icom CI-V protocol instance with a command set.
    ///
    /// - Parameters:
    ///   - transport: The serial transport to use
    ///   - civAddress: CI-V bus address (user-configurable, defaults to radio's default)
    ///   - radioModel: The specific radio model (determines command set)
    ///   - commandSet: Radio-specific command set for formatting commands
    ///   - capabilities: The capabilities of this radio model
    public init(
        transport: any SerialTransport,
        civAddress: UInt8? = nil,
        radioModel: IcomRadioModel,
        commandSet: any CIVCommandSet,
        capabilities: RigCapabilities
    ) {
        self.transport = transport
        self.radioModel = radioModel
        self.civAddress = civAddress ?? radioModel.defaultCIVAddress
        self.commandSet = commandSet
        self.capabilities = capabilities
    }

    // MARK: - Connection

    public func connect() async throws {
        try await withCATTransaction {
            try await connectInTransaction()
        }
    }

    func connectInTransaction() async throws {
        selectedVFOModeCommandRejected = false
        dspFilterWidthCommandRejected = false
        currentVFO = .a
        selectionReadAtConnect = nil
        linkEchoes = nil
        try await transport.open()
        // Flush any pending data
        try await transport.flush()
        await readSelectedVFOAtConnect()
    }

    public func disconnect() async {
        await transactionGate.acquire()
        await transport.close()
        await transactionGate.release()
    }

    internal func setAsyncFrameHandler(
        _ handler: (@Sendable (CIVFrame) async -> Void)?
    ) {
        asyncFrameHandler = handler
    }

    internal func asyncState(for frame: CIVFrame) throws -> AsyncState? {
        guard frame.isAsyncBroadcast else { return nil }

        // Transceive broadcasts use 0x00 (frequency) and 0x01 (mode).
        // Those differ from the normal CAT read commands, 0x03 and 0x04.
        if frame.command == [0x00] {
            return .frequency(
                vfo: .a,
                hz: try BCDEncoding.decodeFrequency(frame.data)
            )
        }

        if frame.command == [0x01], !frame.data.isEmpty {
            let modeCode = frame.data[0]
            let filter = frame.data.count >= 2 ? frame.data[1] : CIVFrame.FilterCode.fil1
            let isData = commandSet.parseDataModeFlag(frame) ??
                (filter == CIVFrame.FilterCode.data && modeCode != CIVFrame.ModeCode.am)
            return .mode(
                vfo: .a,
                mode: try icomCodeToMode(modeCode, filter: filter, isData: isData)
            )
        }

        if frame.command == [CIVFrame.Command.ptt, 0x00], !frame.data.isEmpty {
            return .ptt(enabled: try commandSet.parsePTTResponse(frame))
        }

        return nil
    }

    // See IcomCIVProtocol+Frequency.swift.

    // MARK: - PTT Control

    public func setPTT(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await setPTTInTransaction(enabled)
        }
    }

    func setPTTInTransaction(_ enabled: Bool) async throws {
        // Get command formatting from command set
        let (command, data) = commandSet.setPTTCommand(enabled: enabled)

        let frame = CIVFrame(
            to: civAddress,
            command: command,
            data: data
        )

        try await sendFrame(frame)
        let response = try await receiveFrame()

        guard response.isAck else {
            throw RigError.commandFailed("Radio rejected PTT \(enabled ? "on" : "off")")
        }
    }

    public func getPTT() async throws -> Bool {
        try await withCATTransaction {
            try await getPTTInTransaction()
        }
    }

    func getPTTInTransaction() async throws -> Bool {
        // Get command formatting from command set
        let command = commandSet.readPTTCommand()

        let frame = CIVFrame(
            to: civAddress,
            command: command
        )

        try await sendFrame(frame)
        let response = try await receiveFrame()

        // Parse response using command set
        return try commandSet.parsePTTResponse(response)
    }

    // MARK: - VFO Control

    public func selectVFO(_ vfo: VFO) async throws {
        try await withCATTransaction {
            try await selectVFOInTransaction(vfo)
            currentVFO = vfo
        }
    }

    func selectVFOInTransaction(_ vfo: VFO) async throws {
        // Delegate to the command set so each VFO model
        // (targetable / currentOnly / mainSub / mainSubDualVFO)
        // emits the right bytes. Dual-receiver radios like the
        // IC-7600 reject `0x07 0x00` (VFO A) and require
        // `0x07 0xD0` (Main); the command set encodes that mapping.
        guard let (command, data) = commandSet.selectVFOCommand(vfo) else {
            throw RigError.unsupportedOperation(
                "VFO selection not supported on this radio"
            )
        }

        let frame = CIVFrame(
            to: civAddress,
            command: command,
            data: data
        )

        try await sendFrame(frame)
        let response = try await receiveFrame()

        guard response.isAck else {
            throw RigError.commandFailed("Radio rejected VFO selection")
        }
    }

    // MARK: - Power Control

    public func setPower(_ level: Int) async throws {
        try await withCATTransaction {
            try await setPowerInTransaction(level)
        }
    }

    func setPowerInTransaction(_ level: Int) async throws {
        guard capabilities.powerControl else {
            throw RigError.unsupportedOperation("Power control not supported")
        }

        // `level` is a 0–255 percentage on Icom (PowerUnits.percentage),
        // not watts. See CATProtocol.setPower's doc comment.
        let (command, data) = commandSet.setPowerCommand(value: level)

        let frame = CIVFrame(
            to: civAddress,
            command: command,
            data: data
        )

        try await sendFrame(frame)
        let response = try await receiveFrame()

        guard response.isAck else {
            throw RigError.commandFailed("Radio rejected power setting")
        }
    }

    public func getPower() async throws -> Int {
        try await withCATTransaction {
            try await getPowerInTransaction()
        }
    }

    func getPowerInTransaction() async throws -> Int {
        guard capabilities.powerControl else {
            throw RigError.unsupportedOperation("Power control not supported")
        }

        // Get command formatting from command set
        let command = commandSet.readPowerCommand()

        let frame = CIVFrame(
            to: civAddress,
            command: command
        )

        try await sendFrame(frame)
        let response = try await receiveFrame()

        // Parse response using command set
        return try commandSet.parsePowerResponse(response)
    }

    // MARK: - Split Operation

    public func setSplit(_ enabled: Bool) async throws {
        try await withCATTransaction {
            try await setSplitInTransaction(enabled)
        }
    }

    func setSplitInTransaction(_ enabled: Bool) async throws {
        guard capabilities.hasSplit else {
            throw RigError.unsupportedOperation("Split operation not supported")
        }

        // Build and send command
        // Command 0x0F, data 0x01 for split on, 0x00 for split off
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.split],
            data: [enabled ? 0x01 : 0x00]
        )

        try await sendFrame(frame)
        let response = try await receiveFrame()

        guard response.isAck else {
            throw RigError.commandFailed("Radio rejected split \(enabled ? "on" : "off")")
        }
    }

    public func getSplit() async throws -> Bool {
        try await withCATTransaction {
            try await getSplitInTransaction()
        }
    }

    func getSplitInTransaction() async throws -> Bool {
        guard capabilities.hasSplit else {
            throw RigError.unsupportedOperation("Split operation not supported")
        }

        // Build and send query command
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.split]
        )

        try await sendFrame(frame)
        let response = try await receiveFrame()

        guard response.command[0] == CIVFrame.Command.split,
              !response.data.isEmpty else {
            throw RigError.invalidResponse
        }

        return response.data[0] == 0x01
    }

    // MARK: - Signal Strength

    public func getSignalStrength() async throws -> SignalStrength {
        try await withCATTransaction {
            try await getSignalStrengthInTransaction()
        }
    }

    func getSignalStrengthInTransaction() async throws -> SignalStrength {
        // Build and send query command
        // Command 0x15 (read level), sub-command 0x02 (S-meter)
        let frame = CIVFrame(
            to: civAddress,
            command: [CIVFrame.Command.readLevel, CIVFrame.LevelRead.sMeter]
        )

        try await sendFrame(frame)
        let response = try await receiveFrame()

        // Response should contain command echo and BCD data
        guard response.command.count >= 2,
              response.command[0] == CIVFrame.Command.readLevel,
              response.command[1] == CIVFrame.LevelRead.sMeter,
              response.data.count >= 2 else {
            throw RigError.invalidResponse
        }

        // Decode BCD value (2 bytes, little-endian)
        // Range: 0x0000 to 0x0255 (0-241 in decimal)
        let rawValue = BCDEncoding.decodePower(response.data)

        // Convert to S-units
        // Roughly 24 units per S-unit (0-241 range / 10 S-units ≈ 24)
        // S0-S8: every 24 units
        // S9: at 216 units (9 × 24)
        // S9+: above 216, each 4 units = 1 dB
        let sUnits = min(rawValue / 24, 9)
        let overS9 = sUnits >= 9 ? min((rawValue - 216) / 4, 60) : 0

        return SignalStrength(sUnits: sUnits, overS9: overS9, raw: rawValue)
    }

    // MARK: - Private Methods

    /// Sends a CI-V frame to the radio.
    ///
    /// Flushes the transport's input buffer first when the
    /// command set opts in via
    /// ``CIVCommandSet/requiresPreTransactionFlush``.  This is
    /// required on radios (currently IC-7100 / IC-705) that
    /// share their USB endpoint between async transceive
    /// notifications and CAT command replies — see the
    /// property's docstring for the Hamlib citation
    /// (`frame.c:158-165`) and macwinlink-releases#66 field
    /// report.  On radios that don't need it, the flush is
    /// skipped so async transceive notifications are still
    /// available for anyone building a polling-free UI.
    internal func sendFrame(_ frame: CIVFrame) async throws {
        if commandSet.requiresPreTransactionFlush {
            try await transport.flush()
        }
        // Frames are built with the default source `0xE0`; the IC-92D is
        // addressed from `0x80` (``CIVCommandSet/controllerAddress``).
        let controller = commandSet.controllerAddress
        let frame = frame.from == CIVFrame.controllerAddress && controller != frame.from
            ? CIVFrame(to: frame.to, from: controller, command: frame.command, data: frame.data)
            : frame
        lastSentFrame = frame
        echoSeenForLastSend = false
        let data = Data(frame.bytes())
        try await transport.write(data)
    }

    /// Receives a CI-V frame from the radio, skipping echoes
    /// and unsolicited async broadcasts.
    ///
    /// Icom radios in transceive mode emit unsolicited "async"
    /// frames (frequency change, mode change, spectrum-scope
    /// data) on the same CI-V bus used for CAT command replies.
    /// If we return one of those to the caller, set-then-ACK
    /// operations like `setPTT` see `isAck == false` and throw
    /// `.commandFailed` even though the CAT write succeeded —
    /// macwinlink-releases#66 (IC-7100 field report) was
    /// exactly this bug in the wild.
    ///
    /// Matches Hamlib `rigs/icom/frame.c:216-236` (skip
    /// `icom_is_async_frame` and re-read).  The retry budget is
    /// capped at ``asyncFrameSkipBudget`` per receive so a
    /// mis-behaving bus can't stall the transaction; each
    /// individual read still honors ``responseTimeout``.
    internal func receiveFrame() async throws -> CIVFrame {
        var skipsRemaining = Self.asyncFrameSkipBudget
        var collisionRetries = 0
        var echoPending = commandSet.echoesCommands && !echoSeenForLastSend
        while true {
            let data = try await transport.readUntil(
                terminator: CIVFrame.terminator,
                timeout: responseTimeout
            )

            // `FC` is the CI-V collision byte. No data byte can be 0xFC, so any
            // appearance ends the frame as a collision, as `read_icom_frame`
            // does (`frame.c:699`, `734` at `ba5c3640c`). In its echo stage Hamlib
            // resends, up to 20 times at 500 ms (`frame.c:379-393`; the IC-746
            // answers FC while it tunes). A collision in the reply stage is
            // -RIG_EBUSBUSY (`frame.c:560-563`), which is `.busy` here, with
            // no resend.
            //
            // Hamlib runs the echo stage only while `serial_USB_echo_off` is 0
            // (`frame.c:303`), which it learns from the link: it starts at -1
            // (`icom.c:681`, echo stage skipped), and is set to 0 only when an
            // echo is actually read (`frame.c:455-459`, `icom.c:747-750`). So
            // a definition that declares an echo is not enough: on a link
            // that has not echoed (USB with echo off, LAN), an FC is the reply
            // stage and is busy at once. `linkEchoes` is that learned state.
            // Divergence: Hamlib resets the flag to 1 at the start of every
            // reply stage (`frame.c:445`), so on an echoing link it runs the
            // echo stage on alternate commands only; here it runs on every
            // command once the link has echoed.
            //
            // Divergence from Hamlib: when an unkey is queued, the resends stop
            // and the command fails as busy, so the unkey is not held for up to
            // 10 s behind them (pre-v1.5.0 review I1).
            if data.contains(0xFC) {
                guard echoPending, linkEchoes == true, let resend = lastSentFrame,
                      collisionRetries < Self.collisionRetryBudget,
                      await !transactionGate.unkeyWaiting else {
                    throw RigError.busy
                }
                collisionRetries += 1
                try await CATTransactionGate.pause(for: collisionRetryDelay)
                try await sendFrame(resend)
                continue
            }

            let frame = try CIVFrame.parse(
                Self.restoringSinglePreamble(
                    data, echoOf: echoPending ? lastSentFrame : nil,
                    controller: commandSet.controllerAddress)
            )

            // Skip our own command echo (radios like IC-7100
            // echo every command on the bus before their reply).
            if commandSet.echoesCommands && frame.isEcho {
                echoPending = false
                echoSeenForLastSend = true
                linkEchoes = true
                if skipsRemaining > 0 {
                    skipsRemaining -= 1
                    continue
                } else {
                    // Ran out of skip budget — return whatever we
                    // just read so the caller's isAck check runs
                    // (and produces a proper error) instead of
                    // hanging forever.
                    return frame
                }
            }

            // Skip unsolicited async broadcasts (transceive,
            // spectrum scope). Hamlib's icom_process_async_frame
            // updates its cache with these; our callback updates the
            // controller's cache/events while retaining wire ownership.
            if frame.isUnsolicitedAsync {
                await asyncFrameHandler?(frame)
                if skipsRemaining > 0 {
                    skipsRemaining -= 1
                    continue
                } else {
                    return frame
                }
            }

            // A reply is an ACK/NAK, or carries the command we sent. Any other
            // data frame is a late reply to an earlier command or one meant for
            // another controller; skip it and read on (`frame.c:438-454`,
            // upstream `4a9adfd`). Through v1.4.1 it was returned, so every
            // later reply was read one frame behind.
            if let sent = lastSentFrame, Self.isStrayReply(frame, after: sent) {
                if skipsRemaining > 0 {
                    skipsRemaining -= 1
                    continue
                }
                return frame
            }

            // The reply came without the echo first: this link does not echo.
            if echoPending { linkEchoes = false }
            return frame
        }
    }

    /// True when `frame` is a data frame that does not answer `sent`.
    ///
    /// Hamlib's rule (`icom_frame_matches_cmd`, `frame.c:124-151`): a frame
    /// longer than an ACK whose first byte is not ACK, NAK or collision must
    /// start with the command byte sent and the first subcommand byte, when
    /// there is one. Menu numbers and data are not compared.
    static func isStrayReply(_ frame: CIVFrame, after sent: CIVFrame) -> Bool {
        let body = frame.command + frame.data
        guard body.count >= 2, ![CIVFrame.ack, CIVFrame.nak, 0xFC].contains(body[0]) else { return false }
        let expected = Array(sent.command.prefix(2))
        return !body.starts(with: expected)
    }

    /// Maximum number of echo/async frames `receiveFrame` will
    /// skip before returning whatever it just read (letting the
    /// caller's isAck check surface the error).  Hamlib does not
    /// bound this explicitly — each read is bounded by the port
    /// timeout instead.  We use an explicit cap so a mis-behaving
    /// bus can't stall a transaction indefinitely at the actor
    /// level.
    ///
    /// Chosen conservatively: one command-echo (some radios) +
    /// several async broadcasts in flight (freq change + mode
    /// change + spectrum scope tick) fits comfortably within 8.
    private static let asyncFrameSkipBudget = 8
}
