import Foundation

/// CI-V command set for Icom IC-746 series radios.
///
/// The IC-746 series are HF/6m base station transceivers with legacy CI-V protocol.
/// - **CI-V Address**: 0x56 (IC-746), 0x66 (IC-746PRO / IC-7400)
/// - **Power Display**: Percentage (0-100%), NOT watts
/// - **Command Echo**: Off by default; the IC-7400 turns it on (see below)
/// - **Mode Filter**: NOT required - Uses legacy mode commands without filter byte
/// - **VFO Operation**: Targetable VFO A/B architecture
///
/// ## Key Characteristics
/// 1. **Legacy mode commands**: `0x06 [mode]` without a filter byte. Hamlib
///    drops the passband byte for the IC-746 and IC-746PRO
///    (`icom.c:2216-2229` at ba5c3640c).
/// 2. **Echo**: the radios have only the CI-V remote jack, a single-wire bus,
///    so a standard interface reads back every command. `echoesCommands`
///    lets the receive loop skip that echo when it arrives; a reply without
///    one is still accepted. Hamlib reads and drops the echo at run time
///    (`frame.c:303-323`, `456-460`). The IC-7400 sets it; the IC-746 and
///    IC-746PRO definitions still use the `false` default.
/// 3. **VHF receive**: Includes 2m receive capability (108-174MHz)
/// 4. **IC-746PRO enhancements**: Extended parameters, DCD support, band stacking
///
/// ## Radios Using This Command Set
/// - **IC-746** (0x56) - Basic model, limited parameters
/// - **IC-746PRO** (0x66) - Enhanced with DCD, extended control, 9-char channel descriptions
/// - **IC-7400** (0x66) - The IC-746PRO's name outside the US. Hamlib has no
///   separate model; it is driven as the IC-746PRO (`ic746pro_caps`,
///   `ic746.c:400-418`), VFO A/B only.
///
/// ## Implementation
/// Uses `IcomRadioCommandSet` protocol with:
/// - `vfoModel = .targetable` (VFO A/B, `07 00` / `07 01`)
/// - `requiresModeFilter = false` (legacy mode without filter)
/// - `echoesCommands` as passed to ``init(civAddress:echoesCommands:)``
/// - All methods inherited from protocol default implementations
public struct IC746CommandSet: IcomRadioCommandSet {
    public let civAddress: UInt8
    public let vfoModel: VFOOperationModel = .targetable
    public let requiresModeFilter = false
    public let echoesCommands: Bool
    public let powerUnits: PowerUnits = .percentage
    /// No DATA sub-modes: Hamlib's IC-746 caps don't set
    /// `data_mode_supported`, so `setMode` never sends `0x1A 0x06`.
    public let supportsDataMode = false

    /// Initialize IC-746 command set
    /// - Parameters:
    ///   - civAddress: CI-V address (0x56 for IC-746, 0x66 for IC-746PRO and IC-7400)
    ///   - echoesCommands: Whether to skip the command's own echo before the
    ///     reply. Defaults to `false`; the ``ic746`` and ``ic746PRO`` presets
    ///     and the IC-7400 definition pass `true` (CI-V jack only; see the
    ///     note in `StandardIcomCommandSet.swift`).
    public init(civAddress: UInt8 = 0x56, echoesCommands: Bool = false) {
        self.civAddress = civAddress
        self.echoesCommands = echoesCommands
    }

    // All command methods inherited from IcomRadioCommandSet protocol extension!
    // No need to reimplement:
    // - selectVFOCommand() - uses .targetable model
    // - setModeCommand() - no filter byte
    // - setPowerCommand() - percentage format
    // - setPTTCommand() - standard PTT
    // - setFrequencyCommand() - standard BCD encoding
    // - All parse methods - standard CI-V response parsing
}

// MARK: - Convenience Initializers

extension IC746CommandSet {
    /// IC-746 HF/6m base station transceiver with 2m receive
    public static var ic746: IC746CommandSet {
        IC746CommandSet(civAddress: 0x56, echoesCommands: true)
    }

    /// IC-746PRO HF/6m base station transceiver with enhanced features
    public static var ic746PRO: IC746CommandSet {
        IC746CommandSet(civAddress: 0x66, echoesCommands: true)
    }
}
