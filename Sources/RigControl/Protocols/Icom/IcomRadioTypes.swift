import Foundation

/// Types and enums for Icom radio behavior classification.
///
/// These types help categorize Icom radios by their VFO operation models,
/// command requirements, and other behavioral characteristics.

// MARK: - VFO Operation Model

/// Describes how a radio handles VFO operations.
///
/// Different Icom radios have different approaches to VFO (Variable Frequency Oscillator) management:
/// - Some can target specific VFOs directly in each command
/// - Some operate only on the "current" VFO and require switching first
/// - Dual-receiver radios use Main/Sub band architecture instead of VFO A/B
/// - Some radios (receivers) don't support VFO operations at all
public enum VFOOperationModel: Sendable {
    // Which radio uses which model is set where each command set is
    // built: the `vfoModel:` argument of the `StandardIcomCommandSet`
    // statics (`StandardIcomCommandSet.swift`), the inline command sets
    // in `IcomModels+*.swift`, and the `vfoModel` property of each
    // dedicated command set (`IC7100CommandSet`, `IC9700CommandSet`, ...).
    // The cases below describe the rule rather than list every model, so
    // grep those sites for the current membership.

    /// Single receiver with VFO A/B, where Hamlib treats the radio as
    /// able to address either VFO.
    ///
    /// Wire behavior:
    /// - `selectVFOCommand` emits `0x07 [0x00]` (VFO A) / `0x07 [0x01]`
    ///   (VFO B).
    /// - DATA-mode set uses `0x26 [vfo, mode, data, filter]` only when
    ///   the command set also sets `acceptsSelectedVFOModeCommand`
    ///   (``IcomRadioCommandSet/supportsTargetableMode``); every other
    ///   `.targetable` radio uses `0x06` then `0x1A 0x06`, as
    ///   `.currentOnly` does.
    ///
    /// The `StandardIcomCommandSet` initializer and `StandardIcomRadio`
    /// default to this case. Few radios use it: the modern single-receiver
    /// HF sets with a targetable mode (IC-7300 family, IC-7700, IC-F8101)
    /// and the dedicated `IC706CommandSet` / `IC746CommandSet`.
    case targetable

    /// Single receiver (or receiver-only) where commands act on the
    /// currently selected VFO, so the caller selects a VFO before
    /// setting it.
    ///
    /// Wire behavior:
    /// - `selectVFOCommand` emits `0x07 [0x00]` (VFO A) / `0x07 [0x01]`
    ///   (VFO B) — same bytes as `.targetable`, but the caller sequences
    ///   `select` before `set` for every operation.
    /// - DATA-mode set, where supported, is `0x06` base mode then
    ///   `0x1A 0x06` to flip the DATA bit.
    ///
    /// This is the usual choice for single-receiver radios without a
    /// Hamlib targetable mode: the older and entry-level HF sets
    /// (IC-7000 / IC-7200 / IC-7410 class), the dedicated
    /// `IC7100CommandSet` (IC-7100, IC-705), the ID-31 and IC-92D
    /// handhelds, the ID-1, and every receiver in the catalog (IC-R8600,
    /// IC-R75, IC-R9500, IC-R20, IC-R6, ...) except the dual-watch
    /// IC-R30.
    ///
    /// The dual-band IC-9100 and IC-910H use it too: Hamlib names their
    /// VFOs A / B on the selected band and maps Main to A and Sub to B
    /// (`07 00` / `07 01`); their bands are selected with
    /// `IcomCIVProtocol.selectBand(_:)` (see `IcomCIVProtocol+DualVFO.swift`).
    ///
    /// **v1.2.6 change:** IC-7000 previously shipped as `.targetable`;
    /// audit surfaced that Hamlib treats it as non-targetable (and
    /// forbids the mode filter byte and DATA-mode dispatch), so it was
    /// re-classified as `.currentOnly` with `requiresModeFilter: false`
    /// and `supportsDataMode: false`.
    case currentOnly

    /// Two receivers (Main and Sub) that can be tuned to different bands
    /// at once, addressed as Main/Sub rather than VFO A/B. Does not use
    /// the `0x26` opcode.
    ///
    /// Wire behavior:
    /// - `selectVFOCommand` emits `0x07 [0xD0]` (Main) / `0x07 [0xD1]`
    ///   (Sub). Callers passing `.a` / `.b` for API compatibility get
    ///   `.a` → Main and `.b` → Sub as a fallback.
    /// - `setDataModeCommand` emits the legacy 2-frame form (`0x06` +
    ///   `0x1A 0x06`).
    ///
    /// Used by the dual-receiver HF flagships (IC-7600 / IC-7610 /
    /// IC-7800 / IC-7851), the V/U dual-band base rigs and mobiles
    /// (IC-905, IC-820H, IC-970, IC-2730, ID-4100, ID-5100), the
    /// ID-51 / ID-52 handhelds, the IC-R30, and the dedicated
    /// `IC756CommandSet`. The IC-9700 uses `.mainSubDualVFO` instead.
    /// The single-receiver IC-7400 is `.targetable` (VFO A/B) through
    /// `IC746CommandSet`, as Hamlib drives it as the IC-746PRO.
    ///
    /// Hamlib flags IC-7600 / IC-7610 / IC-7800 / IC-7851 as
    /// `RIG_TARGETABLE_FREQ | RIG_TARGETABLE_MODE` — potentially eligible
    /// for `.targetable`. The `.mainSub` choice is under audit (see
    /// `Documentation/VFO_MODEL_AUDIT.md`).
    case mainSub

    /// Radio uses Main/Sub receiver architecture with VFO A/B per receiver
    /// (4-state model). Satellite-mode capable.
    ///
    /// Wire behavior:
    /// - `selectVFOCommand` accepts both `.main` / `.sub` (emitting
    ///   `0xD0` / `0xD1`) and `.a` / `.b` (emitting `0x00` / `0x01` on
    ///   the currently-selected receiver).
    /// - `setDataModeCommand` emits the legacy 2-frame form.
    /// - Total of 4 VFO states: Main-A, Main-B, Sub-A, Sub-B.
    /// - Required for satellite-mode operation (independent VFO tracking
    ///   per receiver).
    ///
    /// Used only by the dedicated `IC9700CommandSet` (IC-9700). No
    /// `StandardIcomCommandSet` uses it — the IC-9100 and IC-910H, which
    /// have a matching architecture, are `.currentOnly` because Hamlib
    /// sends `07 00` / `07 01` for their Main / Sub. See
    /// `Documentation/VFO_MODEL_AUDIT.md` for the deferred question.
    case mainSubDualVFO

    /// Radio does not support VFO operations. VFO selection commands
    /// return `nil`.
    ///
    /// No shipping command set uses it. Reserved for scanners and
    /// receivers where dispatch should skip VFO selection entirely;
    /// the catalog receivers use `.currentOnly` (or `.mainSub` for the
    /// IC-R30) today.
    case none
}

// Note: CI-V Frame constants (Command, VFOSelect, ModeCode, LevelRead) are defined in CIVFrame.swift

// MARK: - VFO Code Helpers

/// Helper functions for converting VFO enums to CI-V codes
public enum VFOCodeHelper {
    /// Get standard VFO code for targetable or currentOnly radios
    /// - Parameter vfo: The VFO to convert
    /// - Returns: VFO code (0x00 for A/Main, 0x01 for B/Sub)
    public static func standardCode(for vfo: VFO) -> UInt8 {
        switch vfo {
        case .a, .main:
            return CIVFrame.VFOSelect.vfoA
        case .b, .sub:
            return CIVFrame.VFOSelect.vfoB
        }
    }

    /// Get Main/Sub band selection code for dual-receiver radios (2-state model)
    /// - Parameter vfo: The VFO to convert (.main or .sub)
    /// - Returns: Band selection code if valid, nil if VFO A/B used
    public static func mainSubCode(for vfo: VFO) -> UInt8? {
        switch vfo {
        case .main:
            return CIVFrame.VFOSelect.main  // 0xD0
        case .sub:
            return CIVFrame.VFOSelect.sub   // 0xD1
        case .a, .b:
            // 2-state Main/Sub radios (IC-7600) don't support VFO A/B codes
            return nil
        }
    }

    /// Get VFO A/B selection code for dual-VFO radios (4-state model)
    /// - Parameter vfo: The VFO to convert (.a or .b)
    /// - Returns: VFO selection code if valid, nil if Main/Sub used
    /// - Note: Used by the IC-9700 to select VFO A/B on the current receiver
    public static func dualVFOCode(for vfo: VFO) -> UInt8? {
        switch vfo {
        case .a:
            return CIVFrame.VFOSelect.vfoA  // 0x00
        case .b:
            return CIVFrame.VFOSelect.vfoB  // 0x01
        case .main, .sub:
            // VFO A/B codes don't apply to band selection
            return nil
        }
    }
}
