import Foundation

// Per-manufacturer namespaces that the vendor model files extend.

extension RadioDefinition {

    // MARK: - Vendor namespaces
    //
    // Radio factories are organised by manufacturer. Typing
    // `RadioDefinition.Icom.` in Xcode autocomplete filters to
    // only Icom radios. The per-vendor `<Vendor>Models.swift`
    // files extend the matching namespace below.

    /// Icom CI-V radios — HF transceivers, satellite radios,
    /// D-STAR handhelds, and wideband receivers.
    public enum Icom {}

    /// Yaesu transceivers — FTDX flagships, FT mid-range, and
    /// portable QRP rigs.
    public enum Yaesu {}

    /// Kenwood text-protocol transceivers — TS HF series,
    /// TM mobiles, and TH handhelds.
    public enum Kenwood {}

    /// Elecraft K-series — K2, K3, K3S, K4, KX2, KX3.
    public enum Elecraft {}

    /// Xiegu CI-V-compatible HF SDR transceivers — G90, X6100,
    /// X6200.
    public enum Xiegu {}

    /// Ten-Tec — Orion, Eagle, Jupiter, Pegasus.
    public enum TenTec {}

    /// Lab599 — TX-500 portable HF transceiver using a
    /// Kenwood-compatible CAT.
    public enum Lab599 {}

    /// FlexRadio Systems and compatible SDRs (PowerSDR, Thetis)
    /// that share the Kenwood-derived CAT command set documented
    /// in Hamlib `kenwood/flex6xxx.c`.
    public enum Flex {}

    /// QRP Labs compact HF transceivers.
    public enum QRPLabs {}

    /// Hamgeek Arduino-based HF transceivers.
    public enum Hamgeek {}

    /// DL2MAN transceivers (the (tr)uSDX).
    public enum DL2MAN {}

    // v1.2.0 vendor namespaces — see Documentation/RADIO_PARITY_v1.2.md
    // for the target radio list per vendor. Radios land in follow-up
    // PRs; this plumbing PR creates the empty namespaces so consumer
    // code that references `RadioDefinition.Guohetec` etc. compiles.

    /// Guohetec — Chinese HF SDR transceivers (PMR-171, Q900).
    /// Uses a proprietary binary protocol implemented in Hamlib
    /// `rigs/guohetec/`.
    public enum Guohetec {}

    /// Anytone — Chinese DMR/tri-band transceivers (AT-D578UVIII).
    /// Uses a serial CAT protocol implemented in Hamlib
    /// `rigs/anytone/`.
    public enum Anytone {}

    /// Elad — Italian compact HF SDR transceivers (FDM-DUO).
    /// Uses a text-based protocol implemented in Hamlib
    /// `rigs/elad/`.
    public enum Elad {}

    /// CommRadio — US-designed amateur transceivers (CTX-10).
    /// Uses a small serial protocol implemented in Hamlib
    /// `rigs/commradio/`.
    public enum CommRadio {}

    /// Alinco — Japanese amateur HF budget line (DX-77, DX-SR8).
    /// Uses a text-based protocol implemented in Hamlib
    /// `rigs/alinco/`.
    public enum Alinco {}

    /// AOR — wideband amateur receivers (AR-8600, AR-7030+).
    /// Uses a text-based protocol implemented in Hamlib
    /// `rigs/aor/`.
    public enum AOR {}
}
