import Foundation

// MARK: - Capability trait protocols (Phase 5.1)
//
// Each trait below is a refinement of CATProtocol that adds the
// methods for one specific radio feature. Protocols *opt in* to
// the traits they actually support — there are no "throws on
// unsupported" default implementations to inherit by accident.
//
// Rationale: a fat protocol with default-throw extensions allows
// a conformer to silently "support" a feature it doesn't actually
// implement (by inheriting the default). With trait protocols
// the conformance list is the contract: if a radio doesn't list
// `SupportsAGC`, calling `setAGC` on it will throw
// `.unsupportedOperation` *and the compiler can see this*.
//
// RigController dispatches each call via `as? any SupportsX` so
// app code keeps using the same `rig.setAGC(.fast)` shape it
// always has — only the internal dispatch and the error source
// changed.
//
// Naming convention: `Supports<Feature>` (parallels
// `RigCapabilities.supports*` flags). Unusual for Swift but
// makes the type-predicate reading natural:
// `proto is any SupportsDSP`.

// MARK: - Power control

/// Conforming radios support setting and reading RF transmit power.
public protocol SupportsPower: CATProtocol {
    /// See ``CATProtocol`` doc on the protocol-wide setPower
    /// for the unit semantics (depends on
    /// ``RigCapabilities/powerUnits``).
    func setPower(_ level: Int) async throws

    /// Reads the current RF power level in the radio's native units.
    func getPower() async throws -> Int
}

// MARK: - Split operation

/// Conforming radios support split-VFO operation
/// (receive on one VFO, transmit on another).
public protocol SupportsSplit: CATProtocol {
    /// Enables or disables split.
    func setSplit(_ enabled: Bool) async throws

    /// Returns `true` if split is currently enabled.
    func getSplit() async throws -> Bool
}

// MARK: - Signal strength

/// Conforming radios expose an S-meter reading.
public protocol SupportsSignalStrength: CATProtocol {
    /// Reads the current receive signal strength.
    func getSignalStrength() async throws -> SignalStrength
}

// MARK: - RIT / XIT

/// Conforming radios support Receiver Incremental Tuning.
public protocol SupportsRIT: CATProtocol {
    /// Sets the RIT enabled state and offset.
    func setRIT(_ state: RITXITState) async throws

    /// Reads the current RIT state.
    func getRIT() async throws -> RITXITState
}

/// Conforming radios support Transmitter Incremental Tuning.
public protocol SupportsXIT: CATProtocol {
    /// Sets the XIT enabled state and offset.
    func setXIT(_ state: RITXITState) async throws

    /// Reads the current XIT state.
    func getXIT() async throws -> RITXITState
}

// MARK: - DSP

/// Conforming radios expose Automatic Gain Control.
public protocol SupportsAGC: CATProtocol {
    func setAGC(_ speed: AGCSpeed) async throws
    func getAGC() async throws -> AGCSpeed
}

/// Conforming radios expose the noise blanker.
public protocol SupportsNoiseBlanker: CATProtocol {
    func setNoiseBlanker(_ config: NoiseBlanker) async throws
    func getNoiseBlanker() async throws -> NoiseBlanker
}

/// Conforming radios expose noise reduction (DSP NR).
public protocol SupportsNoiseReduction: CATProtocol {
    func setNoiseReduction(_ config: NoiseReduction) async throws
    func getNoiseReduction() async throws -> NoiseReduction
}

/// Radios that switch noise reduction on or off without writing a level,
/// as Hamlib `RIG_FUNC_NR` does (`icom.c` `16 40`, newcat `NR0n`,
/// `kenwood_set_func` `NRn`). The rigctld bridge's `U NR` uses it so the
/// radio's stored level is left alone.
protocol NoiseReductionSwitch: CATProtocol {
    /// Turns noise reduction on or off and leaves the stored level alone.
    func setNoiseReductionSwitch(_ enabled: Bool) async throws
}

/// Conforming radios set and read the noise-reduction level on its own,
/// without switching NR on or off, as Hamlib `RIG_LEVEL_NR` does.
///
/// The level is Hamlib's 0.0–1.0 fraction, so each protocol can scale it
/// to its own wire range exactly as Hamlib does.
public protocol SupportsNoiseReductionLevel: CATProtocol {
    /// Sets the NR level (0.0–1.0) and leaves NR on or off as it was.
    func setNoiseReductionLevel(_ fraction: Double) async throws
    /// Reads the NR level (0.0–1.0), whether or not NR is on.
    func getNoiseReductionLevel() async throws -> Double
}

/// Conforming radios expose IF filter selection.
public protocol SupportsIFFilter: CATProtocol {
    func setIFFilter(_ filter: IFFilter) async throws
    func getIFFilter() async throws -> IFFilter
}

// MARK: - Audio / RF levels

/// Conforming radios expose AF (audio) gain control.
public protocol SupportsAFGain: CATProtocol {
    func setAFGain(_ level: Int) async throws
    func getAFGain() async throws -> Int
}

/// Conforming radios expose RF (receiver) gain control.
public protocol SupportsRFGain: CATProtocol {
    func setRFGain(_ level: Int) async throws
    func getRFGain() async throws -> Int
}

/// Conforming radios expose a squelch level.
public protocol SupportsSquelch: CATProtocol {
    func setSquelch(_ level: Int) async throws
    func getSquelch() async throws -> Int
}

/// Conforming radios expose the front-end preamplifier.
public protocol SupportsPreamp: CATProtocol {
    func setPreamp(_ level: Int) async throws
    func getPreamp() async throws -> Int
}

/// Conforming radios expose the front-end attenuator.
public protocol SupportsAttenuator: CATProtocol {
    func setAttenuator(_ dB: Int) async throws
    func getAttenuator() async throws -> Int
}

// MARK: - Power state

/// Conforming radios support remote power on/off via CAT.
public protocol SupportsRemotePowerState: CATProtocol {
    func setPowerState(_ on: Bool) async throws
    func getPowerState() async throws -> Bool
}

// MARK: - Memory channels

/// Conforming radios support memory channel storage and recall.
public protocol SupportsMemoryChannels: CATProtocol {
    func setMemoryChannel(_ channel: MemoryChannel) async throws
    func getMemoryChannel(_ number: Int) async throws -> MemoryChannel
    func getMemoryChannelCount() async throws -> Int
    func clearMemoryChannel(_ number: Int) async throws
}

// MARK: - Memory channel selection (Hamlib set_mem / get_mem)

/// Conforming radios can select, and report, the current memory channel
/// number (Hamlib `rig_set_mem` / `rig_get_mem`, rigctld `E` / `e`).
///
/// This only moves the radio's channel cursor. It neither reads nor writes
/// channel contents; see ``SupportsMemoryChannels`` for that.
///
/// Which models provide each direction is Hamlib's `set_mem` / `get_mem`
/// declaration (`HamlibMemoryManifest`). ``RigController`` gates on it, so a
/// conformer may implement both directions for every model of its family.
public protocol SupportsMemorySelection: CATProtocol {
    /// Selects memory channel `number` (Hamlib `set_mem`).
    /// - Parameters:
    ///   - number: Channel number in the radio's own numbering.
    ///   - vfo: Target receiver for radios with more than one (TS-990S Main/Sub,
    ///     FTX-1); nil means the current one.
    func selectMemoryChannel(_ number: Int, vfo: VFO?) async throws

    /// Reads the current memory channel number (Hamlib `get_mem`).
    func selectedMemoryChannel(vfo: VFO?) async throws -> Int
}

// MARK: - Transmit meters (Phase 4.1)

/// Conforming radios expose transmit-side meter readings.
///
/// Not every conformer supports every meter — the per-meter
/// `supports*Meter` flags on ``RigCapabilities`` are still the
/// authoritative gate for *which* meters work. Conforming to
/// `SupportsTXMeters` only declares that the radio exposes the
/// metering API at all (so the type system knows about the
/// methods).
public protocol SupportsTXMeters: CATProtocol {
    func getRFPowerOut() async throws -> MeterReading
    func getSWR() async throws -> MeterReading
    func getALC() async throws -> MeterReading
    func getComp() async throws -> MeterReading
    func getVoltage() async throws -> MeterReading
    func getCurrent() async throws -> MeterReading
}

// MARK: - CW (Phase 4.2)

/// Conforming radios expose the built-in CW keyer
/// (speed / pitch / break-in mode).
public protocol SupportsCWKeyer: CATProtocol {
    func setCWSpeed(_ speed: CWSpeed) async throws
    func getCWSpeed() async throws -> CWSpeed
    func setCWPitch(_ pitch: CWPitch) async throws
    func getCWPitch() async throws -> CWPitch
    func setBreakIn(_ mode: BreakInMode) async throws
    func getBreakIn() async throws -> BreakInMode
}

/// Conforming radios support radio-generated CW message
/// transmission (text → Morse via CAT).
public protocol SupportsSendCW: CATProtocol {
    func sendCW(_ text: String) async throws
    func stopCW() async throws
}

// MARK: - Scanning (Phase 4.3)

/// Conforming radios support scan control. *Which* scan kinds
/// the radio actually accepts is gated by the `supports*Scan`
/// flags on ``RigCapabilities``.
public protocol SupportsScanning: CATProtocol {
    func startScan(_ kind: ScanKind) async throws
    func stopScan() async throws
}

// MARK: - Antenna (Phase 4.4)

/// Conforming radios support software antenna selection.
public protocol SupportsAntenna: CATProtocol {
    func selectAntenna(_ index: Int) async throws
    func getAntenna() async throws -> Int
}

// MARK: - VFO operations (v1.1 parity)

/// Conforming radios support compound VFO operations
/// (A↔B swap, A→B copy, memory write/recall, ATU tune, …).
/// Which specific operations a radio supports is gated by
/// ``RigCapabilities/supportedVFOOperations``.
public protocol SupportsVFOOperations: CATProtocol {
    /// Performs the requested compound VFO operation.
    /// - Throws: ``RigError/unsupportedOperation(_:)`` if the
    ///   specific op isn't supported by this radio.
    func performVFOOperation(_ op: VFOOperation) async throws
}

// MARK: - Function toggles (v1.1 parity)

/// Conforming radios expose on/off function bits — speech
/// compressor, VOX, CTCSS, lock, ATU enable, etc. Which specific
/// functions a radio actually supports is gated by
/// ``RigCapabilities/supportedFunctions``; callers should consult
/// that set before calling, and `RigController` checks it before
/// dispatching.
public protocol SupportsFunctions: CATProtocol {
    /// Enables or disables a function bit.
    func setFunction(_ function: RigFunction, enabled: Bool) async throws

    /// Reads the current state of a function bit.
    func getFunction(_ function: RigFunction) async throws -> Bool
}

// MARK: - Secondary levels (v1.1 parity)

/// Conforming radios expose microphone gain. Hamlib
/// `RIG_LEVEL_MICGAIN`.
public protocol SupportsMicGain: CATProtocol {
    func setMicGain(_ level: Int) async throws
    func getMicGain() async throws -> Int
}

/// Conforming radios expose the speech-compressor *level*
/// (distinct from the on/off ``RigFunction/compressor`` toggle).
/// Hamlib `RIG_LEVEL_COMP`.
public protocol SupportsCompressorLevel: CATProtocol {
    func setCompressorLevel(_ level: Int) async throws
    func getCompressorLevel() async throws -> Int
}

/// Conforming radios expose the sidetone-monitor level. Hamlib
/// `RIG_LEVEL_MONITOR_GAIN`.
public protocol SupportsMonitorGain: CATProtocol {
    func setMonitorGain(_ level: Int) async throws
    func getMonitorGain() async throws -> Int
}

/// Conforming radios expose VOX gain (sensitivity). Hamlib
/// `RIG_LEVEL_VOXGAIN`.
public protocol SupportsVOXGain: CATProtocol {
    func setVOXGain(_ level: Int) async throws
    func getVOXGain() async throws -> Int
}

/// Conforming radios expose VOX delay (hang time). Hamlib
/// `RIG_LEVEL_VOXDELAY`.
public protocol SupportsVOXDelay: CATProtocol {
    func setVOXDelay(_ level: Int) async throws
    func getVOXDelay() async throws -> Int
}

/// Conforming radios expose IF shift. Hamlib `RIG_LEVEL_IF`.
public protocol SupportsIFShift: CATProtocol {
    func setIFShift(_ level: Int) async throws
    func getIFShift() async throws -> Int
}

/// Radio-family wire support for ``HamlibLevel`` values in Hamlib units.
///
/// A conforming protocol encodes each level the family implements;
/// ``RigController`` additionally gates every call on the model's Hamlib
/// level declarations, so a family implementation need not know which
/// models carry which level.
public protocol SupportsHamlibLevels: CATProtocol {
    /// Levels this protocol family can encode for reading on `model`.
    /// - Parameter model: The radio's `RadioDefinition.fullName`.
    func readableHamlibLevels(model: String) async -> Set<HamlibLevel>
    /// Levels this protocol family can encode for writing on `model`.
    /// - Parameter model: The radio's `RadioDefinition.fullName`.
    func writableHamlibLevels(model: String) async -> Set<HamlibLevel>
    /// Writes a level in Hamlib units.
    /// - Parameters:
    ///   - level: The level.
    ///   - value: The value in Hamlib units.
    ///   - model: The radio's `RadioDefinition.fullName`.
    func setHamlibLevel(_ level: HamlibLevel, value: Double, model: String) async throws
    /// Reads a level in Hamlib units.
    /// - Parameters:
    ///   - level: The level.
    ///   - model: The radio's `RadioDefinition.fullName`.
    func hamlibLevel(_ level: HamlibLevel, model: String) async throws -> Double
    /// The unit `level` takes on `model`, where a Hamlib backend departs
    /// from ``HamlibLevel/unit`` (the IC-R75's `PBT_IN`/`PBT_OUT` are Hz,
    /// not 0..1). ``RigController`` checks the 0..1 window only for
    /// ``HamlibLevel/Unit/normalized``.
    /// - Parameters:
    ///   - level: The level.
    ///   - model: The radio's `RadioDefinition.fullName`.
    /// - Returns: The unit; the default implementation returns `level.unit`.
    func hamlibLevelUnit(_ level: HamlibLevel, model: String) async -> HamlibLevel.Unit
}

extension SupportsHamlibLevels {
    /// The level's usual unit, ``HamlibLevel/unit``.
    /// - Parameters:
    ///   - level: The level.
    ///   - model: The radio's `RadioDefinition.fullName` (unused).
    /// - Returns: `level.unit`.
    public func hamlibLevelUnit(_ level: HamlibLevel, model: String) async -> HamlibLevel.Unit {
        level.unit
    }
}

/// Radio-family wire support for ``HamlibParameter`` values in Hamlib units.
///
/// ``RigController`` gates each call on ``supportedParameters(model:)``.
public protocol SupportsHamlibParameters: CATProtocol {
    /// Parameters this radio can read (`readable`) and write (`writable`).
    /// - Parameter model: The radio's `RadioDefinition.fullName`.
    func supportedParameters(model: String) async -> (readable: Set<HamlibParameter>, writable: Set<HamlibParameter>)
    /// Writes a parameter in Hamlib units.
    func setParameter(_ parameter: HamlibParameter, value: Double) async throws
    /// Reads a parameter in Hamlib units.
    func parameter(_ parameter: HamlibParameter) async throws -> Double
}

/// Radio-family support for reading and setting the radio's real-time clock
/// (Hamlib `set_clock` / `get_clock`).
public protocol SupportsClock: CATProtocol {
    /// Whether `model` (a `RadioDefinition.fullName`) has clock support.
    func supportsClock(model: String) async -> Bool
    /// Sets the clock. `RigController` has already validated `clock`.
    func setClock(_ clock: RigClock) async throws
    /// Reads the clock.
    func readClock() async throws -> RigClock
}

extension SupportsNativeChannelRead {
    /// Whether a VFO-target read must answer `-11`, as Hamlib's routine does (see ``SupportsNativeChannelRead``).
    public var refusesWritableChannelRead: Bool { true }
}

/// A backend that reads memory channels itself (Hamlib `get_channel`).
public protocol SupportsNativeChannelRead: CATProtocol {
    /// Reads a memory channel without selecting it.
    ///
    /// ```swift
    /// let channel = try await (rig.rawProtocol as? any SupportsNativeChannelRead)?.readNativeChannel(5, isMemory: true)
    /// ```
    /// - Parameters:
    ///   - number: Channel number in the radio's own numbering (0 for a VFO target).
    ///   - isMemory: `true` when the caller asked for a memory channel by number,
    ///     `false` for a VFO name (Hamlib's `chan->vfo` is then not `RIG_VFO_MEM`).
    /// - Returns: The channel; an empty one has `frequency == 0`.
    /// - Throws: `RigError.unsupportedOperation` for a number outside the radio's
    ///   channel list, or a protocol error.
    func readNativeChannel(_ number: Int, isMemory: Bool) async throws -> NativeChannel

    /// Whether the backend refuses `read_only = 0` (Hamlib `RIG_ENIMPL`, e.g.
    /// `newcat_get_channel`); `false` where the backend ignores the flag
    /// (`ftx1_get_channel`). Defaults to `true`.
    var refusesWritableChannelRead: Bool { get }
}

/// A backend that stores memory channels itself (Hamlib `set_channel`).
public protocol SupportsNativeChannelWrite: CATProtocol {
    /// Programs a memory channel from the fields Hamlib's `channel_t` carries.
    ///
    /// ```swift
    /// var channel = NativeChannel(number: 5, frequency: 145_500_000, mode: "FM")
    /// channel.shift = "-"
    /// try await (rig.rawProtocol as? any SupportsNativeChannelWrite)?.writeNativeChannel(channel)
    /// ```
    /// - Parameter channel: The channel; only the fields the radio's backend stores are used.
    /// - Throws: `RigError.invalidParameter` for a number or mode the radio cannot store.
    func writeNativeChannel(_ channel: NativeChannel) async throws

    /// `false` where the protocol class shares a callback with models whose backend is not
    /// ported (rigctld then answers RPRT -11 before reading the body). Defaults to `true`.
    var implementsNativeChannelWrite: Bool { get }
}

extension SupportsNativeChannelWrite {
    /// Default: the protocol writes channels for every model that reaches it.
    public var implementsNativeChannelWrite: Bool { true }
}
