import Foundation

extension RadioDefinition.Icom {

    // MARK: - VHF/UHF Mobile/D-STAR Transceivers

    /// Icom IC-2730 VHF/UHF dual-band mobile transceiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x90)
    /// - Returns: RadioDefinition for IC-2730
    public static func ic2730(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-2730",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic2730,
            civAddress: civAddress ?? IcomRadioModel.ic2730.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic2730,
                    commandSet: StandardIcomCommandSet.ic2730,
                    capabilities: RadioCapabilitiesDatabase.Icom.ic2730
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic2730(civAddress: $0) }
        )
    }

    /// Icom ID-4100 VHF/UHF D-STAR mobile transceiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x9A)
    /// - Returns: RadioDefinition for ID-4100
    public static func id4100(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "ID-4100",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.id4100,
            civAddress: civAddress ?? IcomRadioModel.id4100.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .id4100,
                    commandSet: StandardIcomCommandSet.id4100,
                    capabilities: RadioCapabilitiesDatabase.Icom.id4100
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.id4100(civAddress: $0) }
        )
    }

    /// Icom ID-5100 VHF/UHF D-STAR mobile transceiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x8C)
    /// - Returns: RadioDefinition for ID-5100
    public static func id5100(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "ID-5100",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.id5100,
            civAddress: civAddress ?? IcomRadioModel.id5100.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .id5100,
                    commandSet: StandardIcomCommandSet.id5100,
                    capabilities: RadioCapabilitiesDatabase.Icom.id5100
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.id5100(civAddress: $0) }
        )
    }

    /// Icom IC-905 VHF/UHF/SHF all-mode transceiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0xAC)
    /// - Returns: RadioDefinition for IC-905
    public static func ic905(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-905",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic905,
            civAddress: civAddress ?? IcomRadioModel.ic905.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic905,
                    // The IC-9100 command set through v1.6.0 (Main / Sub as
                    // `07 D0` / `07 D1`); the IC-9100 itself now maps them
                    // to VFO A / B, as Hamlib does.
                    commandSet: StandardIcomCommandSet(civAddress: 0x7C, vfoModel: .mainSub,
                                                       echoesCommands: true),
                    capabilities: RadioCapabilitiesDatabase.Icom.ic905
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic905(civAddress: $0) }
        )
    }

    /// Icom IC-7400 HF/6m/2m transceiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x66)
    /// - Returns: RadioDefinition for IC-7400
    public static func ic7400(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-7400",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic7400,
            civAddress: civAddress ?? IcomRadioModel.ic7400.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic7400,
                    // The IC-7400 is the IC-746PRO sold outside the US; Hamlib
                    // drives it as the IC-746PRO (`ic746pro_caps`, ic746.c:418 at
                    // ba5c3640c): VFO A/B/MEM only, `targetable_vfo = 0` (:464),
                    // address 0x66 (:402), no filter byte on `06` (icom.c:2216-2229),
                    // no DATA sub-modes. Through v1.5.0 it used the IC-7600's
                    // Main/Sub set and sent `07 D0` / `07 D1` to a single-receiver
                    // radio. Echo skipping stays on: the radio has only the CI-V
                    // jack, whose single-wire bus reads back every command.
                    commandSet: IC746CommandSet(civAddress: 0x66, echoesCommands: true),
                    capabilities: RadioCapabilitiesDatabase.Icom.ic7400
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic7400(civAddress: $0) }
        )
    }

    /// Icom IC-735 HF all-mode transceiver (classic)
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x04)
    /// - Returns: RadioDefinition for IC-735
    public static func ic735(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-735",
            defaultBaudRate: 1200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic735,
            civAddress: civAddress ?? IcomRadioModel.ic735.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic735,
                    commandSet: StandardIcomCommandSet.ic718,
                    capabilities: RadioCapabilitiesDatabase.Icom.ic735
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic735(civAddress: $0) }
        )
    }

    /// Icom IC-751 HF all-mode transceiver (classic)
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x1C)
    /// - Returns: RadioDefinition for IC-751
    public static func ic751(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-751",
            defaultBaudRate: 1200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic751,
            civAddress: civAddress ?? IcomRadioModel.ic751.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic751,
                    commandSet: StandardIcomCommandSet.ic718,
                    capabilities: RadioCapabilitiesDatabase.Icom.ic751
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic751(civAddress: $0) }
        )
    }

    /// Icom IC-970 VHF/UHF all-mode transceiver with satellite mode
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x2E)
    /// - Returns: RadioDefinition for IC-970
    public static func ic970(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-970",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic970,
            civAddress: civAddress ?? IcomRadioModel.ic970.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic970,
                    // IC-9100 command set without DATA sub-modes: Hamlib
                    // `ic970.c` modes are CW/SSB/FM, no `data_mode_supported`.
                    commandSet: StandardIcomCommandSet(civAddress: 0x7C, vfoModel: .mainSub,
                                                       echoesCommands: true,
                                                       supportsDataMode: false),
                    capabilities: RadioCapabilitiesDatabase.Icom.ic970
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic970(civAddress: $0) }
        )
    }

    // MARK: - D-STAR Handhelds (v1.1 parity additions)

    /// Icom ID-31A/E single-band UHF D-STAR handheld (2012).
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0xA0)
    /// - Returns: RadioDefinition for ID-31
    public static func id31(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "ID-31",
            defaultBaudRate: 9600,
            capabilities: RadioCapabilitiesDatabase.Icom.id31,
            civAddress: civAddress ?? IcomRadioModel.id31.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .id31,
                    commandSet: StandardIcomCommandSet.id31,
                    capabilities: RadioCapabilitiesDatabase.Icom.id31
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.id31(civAddress: $0) }
        )
    }

    /// Icom ID-51A/E / ID-51A Plus2 dual-band V/U D-STAR
    /// handheld (2012 / 2016).
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x86)
    /// - Returns: RadioDefinition for ID-51
    public static func id51(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "ID-51",
            defaultBaudRate: 9600,
            capabilities: RadioCapabilitiesDatabase.Icom.id51,
            civAddress: civAddress ?? IcomRadioModel.id51.defaultCIVAddress,
            // ID-51A Plus checked on hardware 2026-12-10 (ID51Validator):
            // frequency, mode, S-meter and PTT through the DATA jack.
            verificationStatus: .hardware,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .id51,
                    commandSet: StandardIcomCommandSet.id51,
                    capabilities: RadioCapabilitiesDatabase.Icom.id51
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.id51(civAddress: $0) }
        )
    }

    /// Icom ID-52A/E / ID-52A Plus2 dual-band V/U D-STAR
    /// handheld (2020 / 2024).
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0xA6 for the original ID-52).
    /// - Returns: RadioDefinition for ID-52
    public static func id52(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "ID-52",
            defaultBaudRate: 9600,
            capabilities: RadioCapabilitiesDatabase.Icom.id52,
            civAddress: civAddress ?? IcomRadioModel.id52.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .id52,
                    commandSet: StandardIcomCommandSet.id52,
                    capabilities: RadioCapabilitiesDatabase.Icom.id52
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.id52(civAddress: $0) }
        )
    }

    /// Icom ID-52A/E PLUS dual-band V/U D-STAR handheld (2024).
    /// Its CI-V surface is implemented from Hamlib `id52plus.c`,
    /// including the 0xB4 address and FIL2 narrow AM/FM modes.
    public static func id52Plus(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "ID-52 PLUS",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.id52,
            civAddress: civAddress ?? IcomRadioModel.id52Plus.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .id52Plus,
                    commandSet: StandardIcomCommandSet.id52Plus,
                    capabilities: RadioCapabilitiesDatabase.Icom.id52
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.id52Plus(civAddress: $0) }
        )
    }

    /// Icom IC-92AD / IC-E92D dual-band D-STAR handheld (2008).
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x01 —
    ///   unusual for Icom; per Hamlib `ic92d.c`).
    /// - Returns: RadioDefinition for IC-92D
    public static func ic92D(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-92D",
            // Hamlib `ic92d.c:108-109` allows 38400 only; 9600 was never in its range.
            defaultBaudRate: 38400,
            capabilities: RadioCapabilitiesDatabase.Icom.ic92D,
            civAddress: civAddress ?? IcomRadioModel.ic92d.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic92d,
                    commandSet: StandardIcomCommandSet.ic92d,
                    capabilities: RadioCapabilitiesDatabase.Icom.ic92D
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic92D(civAddress: $0) }
        )
    }

    /// Icom ID-1 first-generation 1.2 GHz D-STAR mobile (2004)
    ///
    /// The industry's first D-STAR transceiver. FM voice + 128 kbps
    /// DD data mode on the 1240-1300 MHz band, 10 W TX.
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x01)
    /// - Returns: RadioDefinition for IC ID-1
    ///
    /// Note: The default CI-V address 0x01 is shared with the
    /// IC-92AD. If both radios are on the same bus, set a custom
    /// address on one of them.
    public static func id1(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC ID-1",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.id1,
            civAddress: civAddress ?? IcomRadioModel.id1.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .id1,
                    commandSet: StandardIcomCommandSet.id1,
                    capabilities: RadioCapabilitiesDatabase.Icom.id1
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.id1(civAddress: $0) }
        )
    }

}
