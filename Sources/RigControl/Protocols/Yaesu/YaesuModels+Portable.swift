import Foundation

// Yaesu portable and mobile all-mode radio definitions: FT-817/818, FT-857/857D, FT-897/897D.

extension RadioDefinition.Yaesu {

    /// Yaesu FT-817 ultra-compact portable HF/VHF/UHF transceiver
    ///
    /// Uses ``YaesuPortableCAT`` — the pre-newcat 5-byte binary CAT
    /// (opcode `0x01` for set-freq, `0x03` for get-freq/mode, etc.).
    /// See `YaesuPortableCAT.swift` for the full frame reference.
    public static let ft817 = RadioDefinition(
        manufacturer: .yaesu,
        model: "FT-817",
        defaultBaudRate: 38400,
        capabilities: RadioCapabilitiesDatabase.Yaesu.ft817,
        serialDefaults: .yaesuHFPortable,
        protocolFactory: { transport in
            YaesuPortableCAT(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.Yaesu.ft817,
                antennaModel: .ft817,
                txMeterStyle: .ft817,
                vfoSelection: .ft817
            )
        }
    )

    /// Yaesu FT-818 portable QRP HF/VHF/UHF transceiver (successor to FT-817)
    ///
    /// Uses ``YaesuPortableCAT`` — the FT-818 is a QRP-refresh of
    /// the FT-817 with identical CAT; both share Hamlib's
    /// `rigs/yaesu/ft817.c` backend.
    public static let ft818 = RadioDefinition(
        manufacturer: .yaesu,
        model: "FT-818",
        defaultBaudRate: 38400,
        capabilities: RadioCapabilitiesDatabase.Yaesu.ft818,
        serialDefaults: .yaesuHFPortable,
        protocolFactory: { transport in
            YaesuPortableCAT(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.Yaesu.ft818,
                antennaModel: .ft818,
                txMeterStyle: .ft817,
                vfoSelection: .ft817
            )
        }
    )

    /// Yaesu FT-857 HF/VHF/UHF 100W compact mobile transceiver (non-D version)
    ///
    /// Uses ``YaesuPortableCAT``.
    public static let ft857 = RadioDefinition(
        manufacturer: .yaesu,
        model: "FT-857",
        defaultBaudRate: 4800,
        capabilities: RadioCapabilitiesDatabase.Yaesu.ft857,
        serialDefaults: .yaesuHFPortable,
        protocolFactory: { transport in
            YaesuPortableCAT(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.Yaesu.ft857,
                dcsCodeEnablesEncoder: true,
                txMeterStyle: .ft857,
                vfoSelection: .ft857
            )
        }
    )

    /// Yaesu FT-857D HF/VHF/UHF mobile transceiver
    ///
    /// Uses ``YaesuPortableCAT`` — same pre-newcat 5-byte binary CAT
    /// as the FT-817 (they share Hamlib `rigs/yaesu/ft817.c`).
    public static let ft857D = RadioDefinition(
        manufacturer: .yaesu,
        model: "FT-857D",
        defaultBaudRate: 4800,
        capabilities: RadioCapabilitiesDatabase.Yaesu.ft857D,
        serialDefaults: .yaesuHFPortable,
        protocolFactory: { transport in
            YaesuPortableCAT(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.Yaesu.ft857D,
                dcsCodeEnablesEncoder: true,
                txMeterStyle: .ft857,
                vfoSelection: .ft857
            )
        }
    )

    /// Yaesu FT-897 HF/VHF/UHF 100W base/portable transceiver (non-D version)
    ///
    /// Default baud rate is 4800 — this model predates modern Yaesu high-speed CAT.
    /// Uses ``YaesuPortableCAT``.
    public static let ft897 = RadioDefinition(
        manufacturer: .yaesu,
        model: "FT-897",
        defaultBaudRate: 4800,
        capabilities: RadioCapabilitiesDatabase.Yaesu.ft897,
        serialDefaults: .yaesuHFPortable,
        protocolFactory: { transport in
            YaesuPortableCAT(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.Yaesu.ft897,
                dcsCodeEnablesEncoder: true,
                txMeterStyle: .ft897,
                // Hamlib registers no get_vfo / set_vfo for the FT-897 (ft897.c:370-373).
                vfoSelection: .currentOnly
            )
        }
    )

    /// Yaesu FT-897D HF/VHF/UHF base/mobile transceiver
    ///
    /// Uses ``YaesuPortableCAT`` — same pre-newcat 5-byte binary CAT
    /// as the FT-817.
    public static let ft897D = RadioDefinition(
        manufacturer: .yaesu,
        model: "FT-897D",
        defaultBaudRate: 38400,
        capabilities: RadioCapabilitiesDatabase.Yaesu.ft897D,
        serialDefaults: .yaesuHFPortable,
        protocolFactory: { transport in
            YaesuPortableCAT(
                transport: transport,
                capabilities: RadioCapabilitiesDatabase.Yaesu.ft897D,
                dcsCodeEnablesEncoder: true,
                txMeterStyle: .ft897,
                hasClarifierSwitch: false,
                vfoSelection: .ft857
            )
        }
    )

}
