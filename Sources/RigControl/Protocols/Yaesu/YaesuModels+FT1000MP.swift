import Foundation

// Yaesu FT-1000MP family radio definitions (FT-1000MP, MARK-V, MARK-V Field).

extension RadioDefinition.Yaesu {

    // MARK: - Legacy Models (Pre-2005)

    /// Yaesu FT-1000MP HF 100W flagship transceiver with dual receiver (1995)
    ///
    /// Default baud rate is 4800 — lower than modern Yaesu radios.
    ///
    /// Uses ``YaesuFT1000MPCAT`` — the pre-newcat 5-byte binary CAT
    /// with dual-VFO opcodes (0x0A for VFO A freq, 0x8A for VFO B)
    /// and **little-endian** BCD encoding per Hamlib
    /// `rigs/yaesu/ft1000mp.c`. Setters are fire-and-forget; frequency,
    /// mode, and split getters decode the radio's binary status blocks.
    /// PTT readback remains unavailable, matching Hamlib's capability.
    public static let ft1000MP = RadioDefinition(
        manufacturer: .yaesu,
        model: "FT-1000MP",
        defaultBaudRate: 4800,
        capabilities: RadioCapabilitiesDatabase.Yaesu.ft1000MP,
        serialDefaults: .yaesuHFPortable,
        protocolFactory: { transport in
            YaesuFT1000MPCAT(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.Yaesu.ft1000MP
            )
        }
    )

    /// Yaesu FT-1000MP MARK-V — 200W upgrade of the FT-1000MP (2000)
    ///
    /// Same CAT protocol as the FT-1000MP per Hamlib
    /// `rigs/yaesu/ft1000mp.c` line 132: "The FT1000MP MARK-V Field
    /// appears to be identical to FT1000MP, whereas the FT1000MP
    /// MARK-V is a FT1000MP with 200W." Only the maxPower differs —
    /// the CAT surface is bit-for-bit identical.
    public static let ft1000MPMkV = RadioDefinition(
        manufacturer: .yaesu,
        model: "FT-1000MP MARK-V",
        defaultBaudRate: 4800,
        capabilities: RadioCapabilitiesDatabase.Yaesu.ft1000MPMkV,
        serialDefaults: .yaesuHFPortable,
        protocolFactory: { transport in
            YaesuFT1000MPCAT(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.Yaesu.ft1000MPMkV
            )
        }
    )

    /// Yaesu FT-1000MP MARK-V Field — 100W field-portable variant (2001)
    ///
    /// Same CAT protocol as the FT-1000MP per Hamlib
    /// `rigs/yaesu/ft1000mp.c`.
    public static let ft1000MPMkVField = RadioDefinition(
        manufacturer: .yaesu,
        model: "FT-1000MP MARK-V Field",
        defaultBaudRate: 4800,
        capabilities: RadioCapabilitiesDatabase.Yaesu.ft1000MPMkVField,
        serialDefaults: .yaesuHFPortable,
        protocolFactory: { transport in
            YaesuFT1000MPCAT(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.Yaesu.ft1000MPMkVField
            )
        }
    )

}
