import Foundation

// Kenwood TM/TH-F family radio definitions (CR-terminated CAT): TM-D710, TM-V71, TH-F6A, TH-F7E.

extension RadioDefinition.Kenwood {

    // MARK: - v1.2.0 Group E — CR-terminated TH/TM CAT

    /// Kenwood TM-D710(G) — dual-band FM mobile transceiver.
    ///
    /// Uses ``TMFamilyCAT`` — the TM-family radios use a
    /// comma-separated `FO` command with 13 fields per Hamlib
    /// `rigs/kenwood/tmd710.c`. Different from the TH-D72's
    /// fixed-position FO layout, so its own protocol type.
    public static let tmD710 = RadioDefinition(
        manufacturer: .kenwood,
        model: "TM-D710(G)",
        defaultBaudRate: 57600,
        capabilities: RadioCapabilitiesDatabase.Kenwood.tmd710,
        serialDefaults: .kenwoodDesktop,
        protocolFactory: { transport in
            TMFamilyCAT(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.Kenwood.tmd710
            )
        }
    )

    /// Kenwood TM-V71(A) — dual-band FM mobile transceiver.
    ///
    /// Same wire protocol as TM-D710 per Hamlib `rigs/kenwood/tmd710.c`
    /// (both models share the same source file). Minus the D-STAR /
    /// TNC hardware, otherwise identical.
    public static let tmV71 = RadioDefinition(
        manufacturer: .kenwood,
        model: "TM-V71(A)",
        defaultBaudRate: 57600,
        capabilities: RadioCapabilitiesDatabase.Kenwood.tmv71,
        serialDefaults: .standard,
        protocolFactory: { transport in
            TMFamilyCAT(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.Kenwood.tmv71,
                probesIdentityAtConnect: true
            )
        }
    )

    /// Kenwood TH-F6A — tri-band FM/SSB HT (2m + 1.25m + 70cm).
    ///
    /// Uses ``THFamilyCAT`` — the TH-F family uses discrete
    /// per-item commands (`FQ` for frequency, `MD` for mode) rather
    /// than the omnibus FO string TH-D72 / TM-D710 use. Cross-checked
    /// against Hamlib `rigs/kenwood/thf6a.c` + shared `th.c` helpers.
    public static let thF6A = RadioDefinition(
        manufacturer: .kenwood,
        model: "TH-F6A",
        defaultBaudRate: 9600,
        capabilities: RadioCapabilitiesDatabase.Kenwood.thf6a,
        serialDefaults: .standard,
        protocolFactory: { transport in
            THFamilyCAT(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.Kenwood.thf6a,
                identityModels: ["TH-F6"]
            )
        }
    )

    /// Kenwood TH-F7E — European dual-band variant of TH-F6A.
    ///
    /// Same wire protocol as TH-F6A per Hamlib `rigs/kenwood/thf7.c`
    /// (both share `th.c` helpers). 2m + 70cm TX only.
    public static let thF7E = RadioDefinition(
        manufacturer: .kenwood,
        model: "TH-F7E",
        defaultBaudRate: 9600,
        capabilities: RadioCapabilitiesDatabase.Kenwood.thf7e,
        serialDefaults: .standard,
        protocolFactory: { transport in
            THFamilyCAT(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.Kenwood.thf7e,
                identityModels: ["TH-F7"]
            )
        }
    )

}
