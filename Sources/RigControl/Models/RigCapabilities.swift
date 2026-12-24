import Foundation

/// Represents a frequency range for a radio transceiver.
public struct FrequencyRange: Sendable, Codable, Equatable {
    /// Minimum frequency in Hz
    public let min: UInt64

    /// Maximum frequency in Hz
    public let max: UInt64

    /// Creates a frequency range from min/max in Hz.
    public init(min: UInt64, max: UInt64) {
        self.min = min
        self.max = max
    }
}

/// Represents a detailed frequency range with mode and transmit capability information.
public struct DetailedFrequencyRange: Sendable, Codable, Equatable {
    /// Minimum frequency in Hz
    public let min: UInt64

    /// Maximum frequency in Hz
    public let max: UInt64

    /// Operating modes supported in this frequency range
    public let modes: Set<Mode>

    /// Whether the radio can transmit in this frequency range
    public let canTransmit: Bool

    /// Band name (e.g., "160m", "80m", "40m", "20m")
    public let bandName: String?

    /// Creates a detailed frequency range with mode and transmit
    /// flags attached.
    ///
    /// - Parameters:
    ///   - min: Minimum frequency in Hz.
    ///   - max: Maximum frequency in Hz.
    ///   - modes: Modes the radio supports in this range.
    ///   - canTransmit: Whether the radio is licensed to transmit
    ///     in this range (some HF radios are RX-only on certain bands).
    ///   - bandName: Optional band label for display ("20m", "70cm").
    public init(min: UInt64, max: UInt64, modes: Set<Mode>, canTransmit: Bool, bandName: String? = nil) {
        self.min = min
        self.max = max
        self.modes = modes
        self.canTransmit = canTransmit
        self.bandName = bandName
    }

    /// Check if a frequency is within this range
    public func contains(_ frequency: UInt64) -> Bool {
        return frequency >= min && frequency <= max
    }
}

/// Power control units used by different radio manufacturers.
///
/// - **Icom and Xiegu (CI-V) use percentage (0-100%).** CI-V `14 0A`
///   is a BCD 0-255 fraction of rated output, independent of the
///   radio's wattage: Hamlib sends `fraction × 255` for every model
///   (`icom.c:3558`), 10 W IC-705 and 200 W IC-7851 alike.
/// - **Kenwood, Yaesu newcat and Elecraft use watts.** `PC` is watts
///   (Hamlib `kenwood.c:3459` `val.f * power_max`; newcat RFPOWER step
///   `1/200` on the FTDX-101MP, `ftdx101mp.c:121`; `k3.c:2023`).
public enum PowerUnits: Sendable, Codable, Equatable {
    /// Power specified as percentage (0-100%) of rated output.
    /// Used by every CI-V radio (Icom, Xiegu).
    case percentage

    /// Power specified in watts (0 to max watts).
    /// Used by Kenwood, Yaesu, Elecraft and the other text protocols.
    case watts(max: Int)

    /// Convert user input (percentage or watts) to BCD scale (0-255) for CI-V
    /// - Parameter value: Power value in percentage (0-100) or watts depending on unit type
    /// - Returns: BCD scale value (0-255)
    public func toScale(_ value: Int) -> Int {
        switch self {
        case .percentage:
            // For percentage radios: 0-100% maps to 0-255
            let clamped = min(max(value, 0), 100)
            return (clamped * 255) / 100
        case .watts(let maxPower):
            // For watt-based radios: 0-maxWatts maps to 0-255
            let clamped = min(max(value, 0), maxPower)
            return (clamped * 255) / maxPower
        }
    }

    /// Convert BCD scale (0-255) from CI-V to user-facing value
    /// - Parameter scale: BCD scale value (0-255)
    /// - Returns: Power value in percentage (0-100) or watts depending on unit type
    public func fromScale(_ scale: Int) -> Int {
        switch self {
        case .percentage:
            // For percentage radios: 0-255 maps to 0-100%
            return (scale * 100) / 255
        case .watts(let maxPower):
            // For watt-based radios: 0-255 maps to 0-maxWatts
            return (scale * maxPower) / 255
        }
    }

    /// Display unit suffix for UI
    public var displayUnit: String {
        switch self {
        case .percentage:
            return "%"
        case .watts:
            return "W"
        }
    }
}

/// Describes the capabilities of a specific radio model.
///
/// Different radios support different features. This structure allows the library
/// to query what operations are supported before attempting them.
public struct RigCapabilities: Sendable, Codable {
    /// Radio supports a second VFO (VFO B)
    public let hasVFOB: Bool

    /// Radio supports split operation (transmit on VFO B, receive on VFO A)
    public let hasSplit: Bool

    /// Radio supports RF power level control
    public let powerControl: Bool

    /// Rated maximum transmit power in watts, or `0` for a receiver.
    ///
    /// Always watts, even when ``powerUnits`` is `.percentage`: on Icom
    /// and Xiegu ``RigController/setPower(_:)`` takes 0–100 percent of
    /// this figure. The rigctld bridge reports it as `Max power:` in
    /// `\dump_caps` and as the TX-range high power (in mW) in
    /// `\dump_state`, and uses it for `power2mW` / `mW2power` on radios
    /// without a Hamlib power table.
    public let maxPower: Int

    /// Supported operating modes
    public let supportedModes: Set<Mode>

    /// Frequency range in Hz (min, max)
    /// - Note: For detailed frequency ranges with transmit capabilities, use `detailedFrequencyRanges`
    public let frequencyRange: FrequencyRange?

    /// Detailed frequency ranges with mode and transmit capability information
    public let detailedFrequencyRanges: [DetailedFrequencyRange]

    /// Radio has dual receivers (main/sub)
    public let hasDualReceiver: Bool

    /// Radio supports antenna tuner control
    public let hasATU: Bool

    /// Radio supports S-meter signal strength reading
    public let supportsSignalStrength: Bool

    /// Radio requires explicit VFO selection before frequency/mode commands
    /// Some radios (like IC-7100, IC-705) don't require/support the VFO select command (0x07)
    /// and will NAK it. For these radios, set this to false.
    public let requiresVFOSelection: Bool

    /// Radio requires filter byte in mode set command (0x06)
    /// Some radios (like IC-7100, IC-705) reject mode commands that include a filter byte.
    /// For these radios, set this to false and only send the mode byte.
    public let requiresModeFilter: Bool

    /// The unit of the `level` that ``RigController/setPower(_:)`` takes
    /// and ``RigController/power()`` returns.
    ///
    /// - `.percentage` (0–100) on radios driven by ``IcomCIVProtocol``
    ///   (Icom and Xiegu): CI-V `14 0A` is a 0–255 fraction of the rated
    ///   output, whatever the radio's wattage.
    /// - `.watts(max: maxPower)` on every other radio: Kenwood, Yaesu
    ///   newcat and Elecraft `PC` take watts.
    ///
    /// Before v1.3.2 every catalog radio except the FTX-1 said
    /// `.percentage`, which was wrong for the watts radios.
    public let powerUnits: PowerUnits

    /// ITU region for amateur band validation (defaults to Region 2)
    public let region: AmateurRadioRegion

    /// Radio supports RIT (Receiver Incremental Tuning)
    /// Most modern transceivers support RIT
    public let supportsRIT: Bool

    /// Radio supports XIT (Transmitter Incremental Tuning)
    /// Some radios only support RIT (affects both RX/TX), not separate XIT
    public let supportsXIT: Bool

    /// Radio supports CTCSS (Continuous Tone-Coded Squelch System) tone encoding/decoding
    /// Applicable to FM-capable radios with repeater access features
    public let supportsCTCSS: Bool

    /// Radio supports DCS (Digital-Coded Squelch) encoding/decoding
    /// Applicable to FM-capable radios with repeater access features
    public let supportsDCS: Bool

    /// Radio supports duplex offset (repeater +/- offset) configuration
    /// Applicable to FM-capable radios used with repeaters
    public let supportsDuplex: Bool

    /// Available VFO tuning steps in Hz
    /// Empty means the radio uses a continuous tuner with no fixed steps
    /// Common values: [1, 10, 100, 1000, 5000, 9000, 10000, 12500, 25000, 50000, 100000]
    public let availableTuningSteps: [Double]

    // MARK: - Transmit-side meter capabilities (Phase 4.1)
    //
    // One bool per CATProtocol meter accessor. The defaults are
    // `false` so radios automatically inherit a "no TX meters"
    // posture; per-radio definitions opt in. The flags mirror
    // Hamlib's RIG_LEVEL_{SWR,ALC,RFPOWER_METER,COMP_METER,VD_METER,
    // ID_METER} bits for the same radio.

    /// Radio exposes an RF power output meter
    /// (``SupportsTXMeters/getRFPowerOut()``).
    public let supportsRFPowerMeter: Bool

    /// Radio exposes an SWR meter (``SupportsTXMeters/getSWR()``).
    public let supportsSWRMeter: Bool

    /// Radio exposes an ALC meter (``SupportsTXMeters/getALC()``).
    public let supportsALCMeter: Bool

    /// Radio exposes a speech-compressor meter
    /// (``SupportsTXMeters/getComp()``).
    public let supportsCompMeter: Bool

    /// Radio exposes a drain / supply voltage meter
    /// (``SupportsTXMeters/getVoltage()``).
    public let supportsVoltageMeter: Bool

    /// Radio exposes a drain / collector current meter
    /// (``SupportsTXMeters/getCurrent()``).
    public let supportsCurrentMeter: Bool

    // MARK: - CW keyer capabilities (Phase 4.2)

    /// Radio exposes the built-in CW keyer (speed, pitch,
    /// break-in mode). Mirrors Hamlib's `RIG_LEVEL_KEYSPD` /
    /// `RIG_LEVEL_CWPITCH` / `RIG_LEVEL_BKINDL` bits.
    public let supportsCWKeyer: Bool

    /// Radio supports radio-generated CW message transmission
    /// (text → Morse via the CAT bus). Mirrors Hamlib's
    /// `send_morse` op. Distinct from ``supportsCWKeyer`` because
    /// some radios let you query/set keyer parameters but cannot
    /// be told to *send* a message; others do both.
    public let supportsSendCW: Bool

    // MARK: - Scan capabilities (Phase 4.3)
    //
    // Six independent flags mirroring the bits Hamlib defines in
    // RIG_SCAN_* (rig.h). Per-radio support varies — see
    // ScanKind's doc comment for the matrix on our verified radios.

    /// Radio supports VFO scanning (``ScanKind/vfo``).
    public let supportsVFOScan: Bool

    /// Radio supports memory channel scanning (``ScanKind/memory``).
    public let supportsMemoryScan: Bool

    /// Radio supports selected-memory scanning
    /// (``ScanKind/selectedMemory``).
    public let supportsSelectedMemoryScan: Bool

    /// Radio supports priority-channel watch
    /// (``ScanKind/priority``).
    public let supportsPriorityScan: Bool

    /// Radio supports programmed (edge-to-edge) scanning
    /// (``ScanKind/programmed``).
    public let supportsProgrammedScan: Bool

    /// Radio supports delta-frequency scanning
    /// (``ScanKind/deltaF``).
    public let supportsDeltaFScan: Bool

    // MARK: - Antenna (Phase 4.4)

    /// Number of software-selectable antennas the radio has.
    ///
    /// `1` (the default) means a single fixed antenna jack —
    /// ``SupportsAntenna/selectAntenna(_:)`` will throw
    /// ``RigError/unsupportedOperation(_:)``. `2+` means the radio
    /// accepts antenna selection with indices `1...antennaCount`.
    ///
    /// Mirrors Hamlib's per-radio `RIG_ANT_*` set (e.g.
    /// `IC7600_ANTS = RIG_ANT_1 | RIG_ANT_2` → `antennaCount = 2`).
    public let antennaCount: Int

    // MARK: - VFO operations (v1.1 parity)

    /// Compound VFO operations the radio accepts (A↔B swap, A→B
    /// copy, memory write/recall, ATU tune, …). Empty set means
    /// ``RigController/performVFOOperation(_:)`` throws
    /// ``RigError/unsupportedOperation(_:)`` for every op.
    ///
    /// Mirrors Hamlib's per-radio `vfo_ops` mask (the subset of
    /// `RIG_OP_*` bits the radio's `vfo_op` handler actually
    /// services).
    public let supportedVFOOperations: Set<VFOOperation>

    // MARK: - Function toggles (v1.1 parity)

    /// On/off function bits the radio accepts (compressor, VOX,
    /// CTCSS, lock, ATU enable, satellite mode, …). Empty set
    /// means ``RigController/setFunction(_:enabled:)`` throws
    /// ``RigError/unsupportedOperation(_:)`` for every function.
    ///
    /// Mirrors Hamlib's per-radio `has_set_func`/`has_get_func`
    /// bitfields (filtered to the subset SwiftRigControl
    /// exposes via ``RigFunction``).
    public let supportedFunctions: Set<RigFunction>

    // MARK: - Preamp (v1.4)

    /// The preamp settings the radio offers, in Hamlib's units, in stage
    /// order: `preampLevels[0]` is ``RigController/setPreamp(_:)`` stage
    /// 1, `preampLevels[1]` stage 2. Empty means unknown.
    ///
    /// Mirrors Hamlib's per-model `.preamp` list. Hamlib clients send
    /// these values over rigctld (`L PREAMP 10` on an IC-7600), and
    /// Hamlib maps them to a stage by position (`icom.c:3650-3675`). Icom
    /// HF radios list dB (IC-7600 `[10, 16]`). Radios whose preamps have
    /// no dB rating list `[1, 2]` (IC-7300).
    public var preampLevels: [Int] { preampLevelStorage ?? [] }

    /// Optional so `RigCapabilities` encoded before v1.4 still decodes.
    private let preampLevelStorage: [Int]?

    /// Creates a capability set. Every parameter has a sensible
    /// default — the defaults describe a typical full-featured HF
    /// transceiver. Override only the fields that differ for the
    /// specific radio you're modeling.
    ///
    /// All capability flags are advisory: ``RigController`` and the
    /// underlying ``CATProtocol`` consult them to decide whether to
    /// attempt an operation or throw ``RigError/unsupportedOperation(_:)``.
    ///
    /// `powerUnits` defaults to `.watts(max: maxPower)`; pass
    /// `.percentage` for a CI-V radio. Before v1.3.2 the default was
    /// `.percentage`.
    public init(
        hasVFOB: Bool = true,
        hasSplit: Bool = true,
        powerControl: Bool = true,
        maxPower: Int = 100,
        supportedModes: Set<Mode> = Set(Mode.allCases),
        frequencyRange: FrequencyRange? = nil,
        detailedFrequencyRanges: [DetailedFrequencyRange] = [],
        hasDualReceiver: Bool = false,
        hasATU: Bool = false,
        supportsSignalStrength: Bool = true,
        requiresVFOSelection: Bool = true,
        requiresModeFilter: Bool = true,
        powerUnits: PowerUnits? = nil,
        region: AmateurRadioRegion = .region2,
        supportsRIT: Bool = true,
        supportsXIT: Bool = true,
        supportsCTCSS: Bool = false,
        supportsDCS: Bool = false,
        supportsDuplex: Bool = false,
        availableTuningSteps: [Double] = [],
        supportsRFPowerMeter: Bool = false,
        supportsSWRMeter: Bool = false,
        supportsALCMeter: Bool = false,
        supportsCompMeter: Bool = false,
        supportsVoltageMeter: Bool = false,
        supportsCurrentMeter: Bool = false,
        supportsCWKeyer: Bool = false,
        supportsSendCW: Bool = false,
        supportsVFOScan: Bool = false,
        supportsMemoryScan: Bool = false,
        supportsSelectedMemoryScan: Bool = false,
        supportsPriorityScan: Bool = false,
        supportsProgrammedScan: Bool = false,
        supportsDeltaFScan: Bool = false,
        antennaCount: Int = 1,
        supportedVFOOperations: Set<VFOOperation> = [],
        supportedFunctions: Set<RigFunction> = [],
        preampLevels: [Int] = []
    ) {
        self.hasVFOB = hasVFOB
        self.hasSplit = hasSplit
        self.powerControl = powerControl
        self.maxPower = maxPower
        self.supportedModes = supportedModes
        self.frequencyRange = frequencyRange
        self.detailedFrequencyRanges = detailedFrequencyRanges
        self.hasDualReceiver = hasDualReceiver
        self.hasATU = hasATU
        self.supportsSignalStrength = supportsSignalStrength
        self.requiresVFOSelection = requiresVFOSelection
        self.requiresModeFilter = requiresModeFilter
        // Watts unless told otherwise: only CI-V radios take a percentage.
        self.powerUnits = powerUnits ?? .watts(max: maxPower)
        self.region = region
        self.supportsRIT = supportsRIT
        self.supportsXIT = supportsXIT
        self.supportsCTCSS = supportsCTCSS
        self.supportsDCS = supportsDCS
        self.supportsDuplex = supportsDuplex
        self.availableTuningSteps = availableTuningSteps
        self.supportsRFPowerMeter = supportsRFPowerMeter
        self.supportsSWRMeter = supportsSWRMeter
        self.supportsALCMeter = supportsALCMeter
        self.supportsCompMeter = supportsCompMeter
        self.supportsVoltageMeter = supportsVoltageMeter
        self.supportsCurrentMeter = supportsCurrentMeter
        self.supportsCWKeyer = supportsCWKeyer
        self.supportsSendCW = supportsSendCW
        self.supportsVFOScan = supportsVFOScan
        self.supportsMemoryScan = supportsMemoryScan
        self.supportsSelectedMemoryScan = supportsSelectedMemoryScan
        self.supportsPriorityScan = supportsPriorityScan
        self.supportsProgrammedScan = supportsProgrammedScan
        self.supportsDeltaFScan = supportsDeltaFScan
        self.antennaCount = max(1, antennaCount)
        self.supportedVFOOperations = supportedVFOOperations
        self.supportedFunctions = supportedFunctions
        self.preampLevelStorage = preampLevels.isEmpty ? nil : preampLevels
    }

    /// Full-featured radio capabilities (for high-end transceivers)
    public static let full = RigCapabilities(
        hasVFOB: true,
        hasSplit: true,
        powerControl: true,
        maxPower: 100,
        supportedModes: Set(Mode.allCases),
        frequencyRange: FrequencyRange(min: 30_000, max: 470_000_000),
        hasDualReceiver: true,
        hasATU: true,
        supportsSignalStrength: true,
        requiresVFOSelection: true,
        supportsRIT: true,
        supportsXIT: true
    )

    /// Basic radio capabilities (for simple transceivers)
    public static let basic = RigCapabilities(
        hasVFOB: false,
        hasSplit: false,
        powerControl: false,
        maxPower: 100,
        supportedModes: [.lsb, .usb, .cw, .fm],
        frequencyRange: nil,
        hasDualReceiver: false,
        hasATU: false,
        supportsSignalStrength: false,
        requiresVFOSelection: false,
        supportsRIT: false,
        supportsXIT: false
    )
}

// MARK: - Frequency Validation

public extension RigCapabilities {
    /// Check if a frequency is valid for this radio (within any receive or transmit range)
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: `true` if the frequency is within the radio's capabilities
    func isFrequencyValid(_ frequency: UInt64) -> Bool {
        // If no detailed ranges, fall back to basic frequencyRange check
        if detailedFrequencyRanges.isEmpty {
            return frequencyRange?.min ?? 0 <= frequency && frequency <= frequencyRange?.max ?? UInt64.max
        }

        return detailedFrequencyRanges.contains { $0.contains(frequency) }
    }

    /// Check if the radio can transmit on a given frequency
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: `true` if the radio can transmit on this frequency
    func canTransmit(on frequency: UInt64) -> Bool {
        // If no detailed ranges, assume can transmit if frequency is valid
        if detailedFrequencyRanges.isEmpty {
            return isFrequencyValid(frequency)
        }

        return detailedFrequencyRanges.first { $0.contains(frequency) }?.canTransmit ?? false
    }

    /// Get supported modes for a specific frequency
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: Set of modes supported at this frequency, or all supported modes if not specified
    func supportedModes(for frequency: UInt64) -> Set<Mode> {
        // If no detailed ranges, return all supported modes
        if detailedFrequencyRanges.isEmpty {
            return supportedModes
        }

        return detailedFrequencyRanges.first { $0.contains(frequency) }?.modes ?? []
    }

    /// Get band name for a frequency (e.g., "40m", "20m")
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: Band name if available, otherwise `nil`
    func bandName(for frequency: UInt64) -> String? {
        return detailedFrequencyRanges.first { $0.contains(frequency) }?.bandName
    }

    /// Get the detailed frequency range that contains the given frequency
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: The `DetailedFrequencyRange` containing this frequency, or `nil` if not found
    func frequencyRange(containing frequency: UInt64) -> DetailedFrequencyRange? {
        return detailedFrequencyRanges.first { $0.contains(frequency) }
    }

    /// Check if a frequency is within an amateur radio band for this radio's region
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: `true` if the frequency is within an amateur band for the configured region
    func isInAmateurBand(_ frequency: UInt64) -> Bool {
        switch region {
        case .region1:
            return Region1AmateurBand.band(for: frequency) != nil
        case .region2:
            return Region2AmateurBand.band(for: frequency) != nil
        case .region3:
            return Region3AmateurBand.band(for: frequency) != nil
        }
    }

    /// Get the amateur band name for a frequency based on this radio's region
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: Amateur band name (e.g., "20m", "40m") or `nil` if not in an amateur band
    func amateurBandName(for frequency: UInt64) -> String? {
        switch region {
        case .region1:
            return Region1AmateurBand.band(for: frequency)?.displayName
        case .region2:
            return Region2AmateurBand.band(for: frequency)?.displayName
        case .region3:
            return Region3AmateurBand.band(for: frequency)?.displayName
        }
    }

    /// Check if both the radio supports the frequency AND it's within amateur band allocations
    /// - Parameter frequency: Frequency in Hz
    /// - Returns: `true` if the frequency is both valid for the radio and within amateur bands
    func isValidAmateurFrequency(_ frequency: UInt64) -> Bool {
        return isFrequencyValid(frequency) && isInAmateurBand(frequency)
    }
}
