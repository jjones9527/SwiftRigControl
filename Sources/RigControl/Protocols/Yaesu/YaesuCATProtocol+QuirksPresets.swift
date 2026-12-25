import Foundation

// The per-model quirks presets (classic, newcat, FT-2000, FTDX, FT-710, FT-450, FT-891),
// split from YaesuCATProtocol+Quirks.swift to keep that file under the 500-line soft cap.

extension YaesuCATProtocol.Quirks {
    /// Portable / mobile radios (FT-817/818/857/897/847/920/100/
    /// 1000MP): pre-newcat binary CAT — this shared newcat
    /// implementation does not drive them anyway, but for the
    /// factories that reference this struct we default to the
    /// classic (non-newcat) semantics.
    public static let classic = YaesuCATProtocol.Quirks()

    /// FT-950, FT-DX5000/1200, FT-991, FT-991A, FTDX-9000 —
    /// no `ST` command, `FT` uses 2/3 for VFO A/B, `SH%c%02d;`
    /// filter format. Split is not a first-class state on these
    /// radios; operators drive split by explicitly selecting TX
    /// VFO.
    ///
    /// FT-2000 and FTDX-3000 belong to a different SH family
    /// (`SH0%02d;`) — use ``ft2000Family`` for those.
    public static let newcatNoST = YaesuCATProtocol.Quirks(
        supportsSTSplit: false,
        usesFT23ForVFOSelection: true,
        supportsFTVFOSelection: true,
        filterCommandStyle: .qualifierOnly
    )

    /// FT-2000 / FTDX-3000 — same `ST` / `FT` behavior as
    /// ``newcatNoST`` but the SH (IF filter / bandwidth) command
    /// uses the `SH0%02d;` form (no VFO byte, just a fixed
    /// zero). Hamlib `newcat.c:9210`, `newcat.c:9481`.
    public static let ft2000Family = YaesuCATProtocol.Quirks(
        supportsSTSplit: false,
        usesFT23ForVFOSelection: true,
        supportsFTVFOSelection: true,
        filterCommandStyle: .zeroWithoutQualifier
    )

    /// FT-DX10, FT-DX101D, FT-DX101MP — full `ST` support and
    /// `FT` uses 2/3 for VFO selection. Prefer the family-
    /// specific presets ``ftdx10Family`` and ``ftdx101Family``
    /// where possible: FTDX-10 uses `SH00%02d;` while the
    /// FTDX-101 pair uses `SH%c%d%02d;` (VFO + narrow flag).
    /// This preset defaults to the ``SHCommandStyle/qualifierOnly``
    /// form and is retained for source compatibility.
    public static let newcatWithSTDX = YaesuCATProtocol.Quirks(
        supportsSTSplit: true,
        usesFT23ForVFOSelection: true,
        supportsFTVFOSelection: true
    )

    /// FT-DX10 — ST-DX split, `FT` 2/3 VFO, and the double-zero
    /// SH form (`SH00%02d;`). Has RIG_TARGETABLE_MODE. Hamlib
    /// `newcat.c:9214`, `rigs/yaesu/ftdx10.c:.targetable_vfo`.
    public static let ftdx10Family = YaesuCATProtocol.Quirks(
        supportsSTSplit: true,
        usesFT23ForVFOSelection: true,
        supportsFTVFOSelection: true,
        filterCommandStyle: .doubleZero,
        hasTargetableMode: true
    )

    /// FT-DX101D / FT-DX101MP — ST-DX split, `FT` 2/3 VFO, and
    /// the VFO-plus-narrow SH form (`SH%c%d%02d;`). The narrow
    /// flag reflects the actual bandwidth-on state on these
    /// radios (unlike the FT-891 which always sends `1`). Has
    /// RIG_TARGETABLE_MODE. Hamlib `newcat.c:9205-9207`,
    /// `rigs/yaesu/ftdx101.c:.targetable_vfo`.
    ///
    /// **Implementation note:** SwiftRigControl's `IFFilter` API
    /// has three symbolic slots and no separate "bandwidth off"
    /// state, so this preset always emits the flag as `1`. That
    /// matches how flrig and WSJT-X drive DX101 in practice.
    public static let ftdx101Family = YaesuCATProtocol.Quirks(
        supportsSTSplit: true,
        usesFT23ForVFOSelection: true,
        supportsFTVFOSelection: true,
        filterCommandStyle: .vfoAndNarrow(narrowAlwaysOn: false),
        hasTargetableMode: true
    )

    /// FT-710 — supports `ST` split, uses classic `FT0;`/`FT1;`
    /// for VFO A/B selection, and the double-zero SH form
    /// (`SH00%02d;`). Has RIG_TARGETABLE_MODE. Hamlib
    /// `newcat.c:9214`, `rigs/yaesu/ft710.c:.targetable_vfo`.
    public static let ft710 = YaesuCATProtocol.Quirks(
        supportsSTSplit: true,
        usesFT23ForVFOSelection: false,
        supportsFTVFOSelection: true,
        filterCommandStyle: .doubleZero,
        hasTargetableMode: true,
        // Hamlib drives FT-710 RIT/XIT with the CF clarifier commands
        // (ft710.c:281-284 newcat_set_clarifier_frequency, CF%c01%+05d;
        // newcat_set_clarifier, CF%c00%d%d000, newcat.c:11236-11290),
        // the same scheme as the FTX-1. Through v1.3.1 it used
        // RC / RU / RT / XT.
        usesFTX1ClarifierCommands: true
    )

    /// FT-450 / FT-450D — `ST` means Step, not Split, on this
    /// radio. Hamlib explicitly disables split via `ST`
    /// (`newcat.c:8327`). Fall back to `FT` for VFO selection.
    /// SH uses the default `qualifierOnly` form.
    public static let ft450 = YaesuCATProtocol.Quirks(
        supportsSTSplit: false,
        usesFT23ForVFOSelection: false,
        supportsFTVFOSelection: true,
        filterCommandStyle: .qualifierOnly
    )

    /// FT-891 — no `FT` command per `newcat.c:516`. Its dedicated
    /// backend uses ST for split and also accepts ST2 (+5 kHz).
    /// Explicit TX VFO selection remains unavailable. SH
    /// uses `SH%c%d%02d;` with the narrow flag always `1`
    /// per Hamlib `newcat.c:9207`.
    public static let ft891 = YaesuCATProtocol.Quirks(
        // Hamlib's FT-891 has its own split: `ST1;` / `ST0;`
        // (ft891.c:377-420), although the shared newcat table
        // lists no ST for it.
        supportsSTSplit: true,
        supportsOffsetSplitStatus: true,
        usesFT23ForVFOSelection: false,
        supportsFTVFOSelection: false,
        filterCommandStyle: .vfoAndNarrow(narrowAlwaysOn: true)
    )
}
