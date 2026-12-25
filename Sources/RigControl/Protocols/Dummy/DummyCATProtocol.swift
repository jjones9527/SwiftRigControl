import Foundation

/// In-memory `CATProtocol` implementation that behaves like a generic
/// radio without any real hardware.
///
/// `DummyCATProtocol` is the Swift analogue of Hamlib's Model 1
/// ("Dummy" rig, `rigs/dummy/dummy.c`). It holds frequency, mode, PTT,
/// VFO, power, split, RIT/XIT, DSP, and memory state as actor-isolated
/// fields and returns them on read. There is no transport, no
/// serialization, and no vendor protocol — just a working radio that
/// app developers can drive through the standard `RigController` API.
///
/// ## When to use it
///
/// - **SwiftUI previews.** Build your `RadioControlView` against
///   `RigController(radio: .dummy(), connection: .mock)` and your
///   `#Preview` works with no hardware.
/// - **Demo and example apps.** Ship a working build that doesn't
///   require a connected rig.
/// - **Integration tests for app code.** Test that "PTT button
///   toggles and the indicator updates" without faking byte sequences.
/// - **Tutorials.** Walk newcomers through SwiftRigControl's API
///   without making them buy a radio first.
///
/// ## When NOT to use it
///
/// - **Testing protocol implementations.** Use ``MockSerialTransport``
///   with the real `CATProtocol` (e.g. `IcomCIVProtocol`) instead.
///   `DummyCATProtocol` does not exercise any vendor byte protocol.
/// - **Reproducing radio quirks.** The dummy is "compliant" — it
///   accepts any frequency, any mode, any power level within the
///   advertised capabilities. Real radios reject more than that.
///
/// ## Example
///
/// ```swift
/// let rig = try RigController(radio: .dummy(), connection: .mock)
/// try await rig.connect()
///
/// try await rig.setFrequency(14_230_000, vfo: .a)
/// try await rig.setMode(.usb, vfo: .a)
/// try await rig.setPTT(true)
///
/// let f = try await rig.frequency()       // 14_230_000
/// let m = try await rig.mode()            // .usb
/// let tx = try await rig.isPTTEnabled()   // true
/// ```
public actor DummyCATProtocol:
    CATProtocol,
    SupportsPower,
    SupportsSplit,
    SupportsSignalStrength,
    SupportsRIT,
    SupportsXIT,
    SupportsAGC,
    SupportsNoiseBlanker,
    SupportsNoiseReduction,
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

    /// A no-op transport used purely to satisfy `CATProtocol`'s
    /// `transport` requirement. The dummy holds all state internally
    /// and never reads from or writes to the transport.
    public let transport: any SerialTransport

    public let capabilities: RigCapabilities

    // MARK: - In-memory state

    private var connected: Bool = false
    var frequencyByVFO: [VFO: UInt64] = [
        .a: 14_200_000, .b: 14_200_000, .main: 14_200_000, .sub: 144_200_000,
    ]
    var modeByVFO: [VFO: Mode] = [
        .a: .usb, .b: .usb, .main: .usb, .sub: .fm,
    ]
    var currentVFO: VFO = .a
    private var pttOn: Bool = false
    private var powerLevel: Int = 50
    private var splitOn: Bool = false
    var ritState: RITXITState = .disabled
    var xitState: RITXITState = .disabled
    var sMeterRaw: Int = 80   // mid-range S-meter, ~S3
    var agcSpeed: AGCSpeed = .fast
    var noiseBlanker: NoiseBlanker = .off
    var noiseReduction: NoiseReduction = .off
    var ifFilter: IFFilter = .filter1
    var afGain: Int = 128
    var rfGain: Int = 255
    var squelch: Int = 0
    var preamp: Int = 0
    var attenuator: Int = 0
    var powerState: Bool = true
    var memoryChannels: [Int: MemoryChannel] = [:]
    let memoryChannelCount: Int = 99

    /// Simulated TX-meter raw values (0–241), one per
    /// ``MeterReading/Kind``. Defaults are plausible idle readings
    /// — RF power 0, SWR 0 (1:1), voltage ~13.8 V, current ~1 A,
    /// etc. Tests / previews override via ``simulateMeter(_:raw:)``.
    var meterRaw: [MeterReading.Kind: Int] = [
        .rfPower: 0, .swr: 0, .alc: 0, .comp: 0,
        // Voltage default: ~13.8 V on the Icom Vd curve, which
        // linearly maps (13, 10V) → (241, 16V). Solve for 13.8V → raw=157.
        .voltage: 157,
        // Current default: ~1 A on the Id curve (0, 0A) → (97, 10A).
        .current: 10,
    ]

    // CW keyer state — defaults to typical contest operator values
    // (28 WPM, 600 Hz sidetone, semi break-in).
    var cwSpeed: CWSpeed = CWSpeed(wpm: 28)
    var cwPitch: CWPitch = CWPitch(hz: 600)
    var breakInMode: BreakInMode = .semi
    /// Last `sendCW` message — exposed via test helper so unit tests
    /// can assert what was sent without rummaging through frames.
    var lastCWMessage: String = ""
    /// True if a CW send is in progress (cleared by `stopCW`).
    /// Tests can read this via ``isSendingCW`` to verify the abort
    /// path; real radios update this themselves via timing.
    var cwSending: Bool = false

    /// Active scan kind, or nil when no scan is running. Tests read
    /// via ``activeScan``. Real radios update this via the operator's
    /// front-panel actions; the dummy reflects only what was set
    /// through ``startScan(_:)`` / ``stopScan()``.
    var scanState: ScanKind? = nil

    /// Selected antenna (1-based). Defaults to ANT 1.
    var antennaIndex: Int = 1
    var functionState: [RigFunction: Bool] = [:]
    var secondaryLevels: [String: Int] = [:]

    /// Test/preview helper. When non-nil, every operation on the
    /// dummy throws this error instead of returning a normal value.
    /// Lets tests simulate "the radio went away" without yanking a
    /// USB cable. Not part of `CATProtocol`.
    var injectedFailure: RigError?

    // MARK: - Initialization

    /// Required by `CATProtocol`. Constructs a dummy with the full
    /// default capability set (`RigCapabilities()` with all flags at
    /// their default true / sensible values).
    public init(transport: any SerialTransport) {
        self.transport = transport
        self.capabilities = RigCapabilities()
    }

    /// Constructs a dummy with caller-supplied capabilities. Use this
    /// to simulate a VHF/UHF-only radio, a QRP rig, or a receiver that
    /// rejects transmit on certain bands.
    public init(transport: any SerialTransport, capabilities: RigCapabilities) {
        self.transport = transport
        self.capabilities = capabilities
    }

    // MARK: - Connection

    public func connect() async throws {
        // The transport is a no-op, but we open it for symmetry with
        // real protocols — anything observing the transport state
        // (e.g. a `MockSerialTransport` wired in for inspection) sees
        // the same lifecycle a real protocol would produce.
        if let injectedFailure {
            throw injectedFailure
        }
        try await transport.open()
        connected = true
    }

    public func disconnect() async {
        connected = false
        await transport.close()
    }

    // MARK: - Frequency

    public func setFrequency(_ hz: UInt64, vfo: VFO) async throws {
        try requireConnected()
        try requireFrequencyValid(hz)
        frequencyByVFO[vfo] = hz
    }

    public func getFrequency(vfo: VFO) async throws -> UInt64 {
        try requireConnected()
        return frequencyByVFO[vfo] ?? frequencyByVFO[.a] ?? 0
    }

    // MARK: - Mode

    public func setMode(_ mode: Mode, vfo: VFO) async throws {
        try requireConnected()
        guard capabilities.supportedModes.contains(mode) else {
            throw RigError.invalidParameter("Mode \(mode) not supported by this radio")
        }
        modeByVFO[vfo] = mode
    }

    public func getMode(vfo: VFO) async throws -> Mode {
        try requireConnected()
        return modeByVFO[vfo] ?? modeByVFO[.a] ?? .usb
    }

    // MARK: - PTT

    public func setPTT(_ enabled: Bool) async throws {
        try requireConnected()
        pttOn = enabled
    }

    public func getPTT() async throws -> Bool {
        try requireConnected()
        return pttOn
    }

    // MARK: - VFO

    public func selectVFO(_ vfo: VFO) async throws {
        try requireConnected()
        currentVFO = vfo
    }

    // MARK: - Power

    public func setPower(_ level: Int) async throws {
        try requireConnected()
        guard capabilities.powerControl else {
            throw RigError.unsupportedOperation("Power control not supported")
        }
        powerLevel = max(0, min(level, capabilities.maxPower))
    }

    public func getPower() async throws -> Int {
        try requireConnected()
        guard capabilities.powerControl else {
            throw RigError.unsupportedOperation("Power control not supported")
        }
        return powerLevel
    }

    // MARK: - Split

    public func setSplit(_ enabled: Bool) async throws {
        try requireConnected()
        guard capabilities.hasSplit else {
            throw RigError.unsupportedOperation("Split operation not supported")
        }
        splitOn = enabled
    }

    public func getSplit() async throws -> Bool {
        try requireConnected()
        return splitOn
    }

    // MARK: - Private helpers

    func requireConnected() throws {
        if let injectedFailure {
            throw injectedFailure
        }
        guard connected else {
            throw RigError.notConnected
        }
    }

    private func requireFrequencyValid(_ hz: UInt64) throws {
        guard let range = capabilities.frequencyRange else {
            return
        }
        guard hz >= range.min, hz <= range.max else {
            throw RigError.invalidParameter(
                "Frequency \(hz) Hz outside dummy radio range \(range.min)–\(range.max) Hz"
            )
        }
    }

    func clamp(_ value: Int) -> Int {
        max(0, min(value, 255))
    }
}
