import Foundation

/// CI-V command set for Icom IC-9700.
///
/// The IC-9700 is a VHF/UHF/1.2GHz all-mode transceiver with dual receiver capability.
/// - **CI-V Address**: 0xA2
/// - **Power Display**: Percentage (0-100%), NOT watts
/// - **Command Echo**: YES - Radio echoes commands before responses (over USB)
/// - **Mode Filter**: NO - Mode commands do NOT include filter byte
/// - **VFO Model**: Main/Sub (dual receiver architecture, NOT VFO A/B)
///
/// ## Key Characteristics
/// 1. **Dual Receiver**: Uses Main (0xD0) and Sub (0xD1) instead of VFO A/B
/// 2. **Mode filter NOT required**: Mode commands use `[mode]` format (no filter byte)
/// 3. **Command echo**: Like IC-7100/IC-705, echoes commands over USB
/// 4. **VHF/UHF/1.2GHz**: 144-148 MHz (2m), 430-450 MHz (70cm), 1240-1300 MHz (23cm)
///
/// ## Power Display
/// Like all Icom radios, the IC-9700 displays power as percentage (0-100%),
/// independent of the actual max power output (100W for IC-9700).
/// Source: Hamlib GitHub issue #533, confirmed across all Icom radios.
///
/// ## Implementation
/// Uses `IcomRadioCommandSet` protocol with:
/// - `vfoModel = .mainSubDualVFO` (4-state: Main/Sub receivers, EACH with VFO A/B)
/// - `requiresModeFilter = false` (NO filter byte)
/// - `echoesCommands = true` (echoes commands over USB)
/// - All methods inherited from protocol default implementations
public struct IC9700CommandSet: IcomRadioCommandSet {
    public let civAddress: UInt8 = 0xA2
    public let vfoModel: VFOOperationModel = .mainSubDualVFO  // IC-9700 uses 4-state VFO model
    public let requiresModeFilter = false  // IC-9700 does NOT accept filter byte
    public let echoesCommands = true  // IC-9700 echoes commands over USB
    public let powerUnits: PowerUnits = .percentage

    /// VFO A / B frequency goes through `0x25` (selected / unselected VFO),
    /// as Hamlib does for the IC-9700 (`x25x26_always = 1`, `ic9700.c:205`;
    /// `icom_get_freq`, `icom.c:1734-1752`, Hamlib `8e7062d`).
    ///
    /// On the bench (2026-12-09) the radio answered `0x03` with the Sub
    /// band (145.030 MHz) while the selected band was UHF (444.100 MHz),
    /// which `0x25 0x00` reported. See ``CIVCommandSet/usesSelectedVFOFrequencyCommand``.
    public let usesSelectedVFOFrequencyCommand = true

    /// VFO A / B mode goes through `0x26 [vfo, mode, data, filter]`, as
    /// Hamlib does for the IC-9700 (`icom_get_mode_x26` /
    /// `icom_set_mode_x26`, `icom.c:2251-2409`; `RIG_TARGETABLE_MODE`,
    /// `ic9700.c:277`; Hamlib `8e7062d`).
    ///
    /// On the bench (2026-12-09, LAN) rigctld `M FM 0` changed the Sub band
    /// (VHF) while UHF was selected, and `m` then read the Sub band. See
    /// ``CIVCommandSet/usesSelectedBandModeCommand``.
    public let usesSelectedBandModeCommand = true

    /// Creates the IC-9700 command set. Stateless — one shared
    /// instance is fine.
    public init() {}

    // All command methods inherited from IcomRadioCommandSet protocol extension!
    // No need to reimplement:
    // - selectVFOCommand() - uses .mainSubDualVFO model (Band: Main=0xD0, Sub=0xD1; VFO: A=0x00, B=0x01)
    // - setModeCommand() - NO filter byte for IC-9700
    // - setPowerCommand() - percentage format
    // - setPTTCommand() - standard PTT
    // - setFrequencyCommand() - standard BCD encoding
    // - All parse methods - standard CI-V response parsing
}
