import Foundation

// Per-vendor "what we know works" VFO-operation presets, derived
// from Hamlib's per-radio `vfo_ops` masks. These are the sets
// SwiftRigControl applies to verified radios in the capabilities
// database. Unverified radios default to `[]` — they can opt in
// once someone exercises them against real hardware.

extension Set where Element == VFOOperation {

    /// Standard modern-Icom VFO ops: copy, exchange, memory
    /// write/recall, memory clear, ATU tune. Matches Hamlib
    /// `IC7600_VFO_OPS` / `IC7300_VFO_OPS` / `IC7100_VFO_OPS`.
    public static let icomStandard: Set<VFOOperation> = [
        .copyVFO, .exchange, .vfoToMemory, .memoryToVFO,
        .memoryClear, .tune,
    ]

    /// Modern Icom without an internal ATU (IC-9700, IC-705).
    /// Same as ``icomStandard`` minus `.tune`. Matches Hamlib
    /// `IC9700_VFO_OPS`.
    public static let icomNoATU: Set<VFOOperation> = [
        .copyVFO, .exchange, .vfoToMemory, .memoryToVFO,
        .memoryClear,
    ]

    /// IC-905 / IC-9700-class radios that don't expose `XCHG`.
    /// Matches Hamlib `IC905_VFO_OPS`.
    public static let icom905: Set<VFOOperation> = [
        .copyVFO, .vfoToMemory, .memoryToVFO, .memoryClear, .tune,
    ]

    /// Kenwood TS-2000 / TS-480 / TS-890S: step up/down, band up/down,
    /// VFO copy and ATU tune. Matches Hamlib `TS2000_VFO_OPS`,
    /// `TS480_VFO_OPS` and `TS890_VFO_OPS`, which are the ops
    /// `kenwood_vfo_op` (`kenwood.c:6385`) sends as `UP`, `DN`, `BU`,
    /// `BD`, `VV` and `AC111`. Hamlib has no memory-clear or memory-recall
    /// op for these radios, so this port has none either.
    public static let kenwoodStandard: Set<VFOOperation> = [
        .stepUp, .stepDown, .bandUp, .bandDown, .copyVFO, .tune,
    ]

    /// Kenwood TS-590S / TS-590SG (`TS590_VFO_OPS`): no band up/down.
    public static let kenwoodTS590: Set<VFOOperation> = [
        .stepUp, .stepDown, .copyVFO, .tune,
    ]

    /// Kenwood TS-990S (`TS990S_VFO_OP`, `ts990s.c:46`): band up/down and
    /// tune only.
    public static let kenwoodTS990: Set<VFOOperation> = [
        .bandUp, .bandDown, .tune,
    ]

    /// Kenwood HF radios whose Hamlib backend advertises only `UP` and
    /// `DOWN` (TS-450S, TS-570, TS-690S, TS-850, TS-940S and others).
    public static let kenwoodNoATU: Set<VFOOperation> = [
        .stepUp, .stepDown,
    ]

    /// Standard Yaesu newcat HF set. From `newcat_vfo_op`:
    /// `CPY` ("AB"/"VV"), `XCHG`/`TOGGLE` ("SV"), `FROM_VFO`
    /// ("AM"), `TO_VFO` ("MA"), `UP`/`DOWN`, `BAND_UP`/
    /// `BAND_DOWN`, `TUNE` ("AC002"/"AC003").
    public static let yaesuStandard: Set<VFOOperation> = [
        .copyVFO, .exchange, .toggle,
        .vfoToMemory, .memoryToVFO,
        .stepUp, .stepDown, .bandUp, .bandDown,
        .tune,
    ]

    /// Elecraft K-series. Falls through to `kenwood_vfo_op` in
    /// Hamlib except for `TUNE` (model-specific `SWT` codes).
    /// We model TUNE plus the Kenwood ops K2/K3/K3S/K4 inherit.
    public static let elecraftStandard: Set<VFOOperation> = [
        .stepUp, .stepDown, .bandUp, .bandDown,
        .vfoToMemory, .memoryToVFO, .tune,
    ]
}
