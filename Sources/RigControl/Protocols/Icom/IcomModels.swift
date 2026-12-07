import Foundation

/// Pre-defined Icom radio models with support for custom CI-V addresses.
///
/// ## Design Philosophy
/// All Icom radio definitions are **functions** (not static properties) to support
/// custom CI-V addresses. This is critical for users with multiple radios of the same
/// model, where each radio must have a unique address on the CI-V bus.
///
/// ## Usage Examples
///
/// ### Single Radio (Default Address)
/// ```swift
/// let rig = RigController(
///     radio: .Icom.ic7600(),  // Uses default 0x7A
///     connection: .serial(path: "/dev/ttyUSB0", baudRate: 19200)
/// )
/// ```
///
/// ### Multiple Radios of Same Model (Custom Addresses)
/// ```swift
/// // First IC-7600 with default address
/// let rig1 = RigController(
///     radio: .Icom.ic7600(),  // Address 0x7A (default)
///     connection: .serial(path: "/dev/ttyUSB0", baudRate: 19200)
/// )
///
/// // Second IC-7600 with custom address (user changed on radio to 0x7B)
/// let rig2 = RigController(
///     radio: .Icom.ic7600(civAddress: 0x7B),  // Custom address
///     connection: .serial(path: "/dev/ttyUSB1", baudRate: 19200)
/// )
/// ```
extension RadioDefinition.Icom {

    // MARK: - HF Transceivers

    /// Icom IC-7600 HF/6m all-mode transceiver with dual receiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x7A)
    /// - Returns: RadioDefinition for IC-7600
    public static func ic7600(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-7600",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic7600,
            civAddress: civAddress ?? IcomRadioModel.ic7600.defaultCIVAddress,
            verificationStatus: .hardware,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic7600,
                    commandSet: StandardIcomCommandSet.ic7600,
                    capabilities: RadioCapabilitiesDatabase.Icom.ic7600
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic7600(civAddress: $0) }
        )
    }

    /// Icom IC-7300MK2 HF/6m/4m SDR transceiver — successor to the IC-7300 (2025).
    ///
    /// Ships with CI-V default address **0xB6** (cross-checked against
    /// Hamlib `icom.c:585`).  Icom deliberately chose a new default
    /// so an IC-7300MK2 can coexist on the same CI-V bus as an
    /// IC-7300 (0x94) without collision.  Earlier SwiftRigControl
    /// releases (v1.1.3 – v1.2.14) mistakenly used 0x94 here; on a
    /// factory-default mk2 those releases would have failed to
    /// enumerate the radio.
    ///
    /// At the wire-protocol level, the IC-7300MK2 uses the same
    /// commands as the IC-7300 (Hamlib's `ic7300mk2_caps`
    /// dispatches to `icom_set_freq` / `icom_set_mode` /
    /// `icom_set_ptt` etc., identical to the IC-7300), but it has its
    /// own `StandardIcomCommandSet.ic7300MK2` so the two can diverge.
    /// The mk2's differences from the mk1 are the `1A 05` menu
    /// numbers (beep, backlight, screensaver, clock, VOX delay,
    /// transceive, USB AF level, keyer type, DATA mod source) that
    /// SwiftRigControl does not currently send; they are recorded in
    /// `IcomRadioModel.menuSettingParameter(_:)` for when it does.
    ///
    /// - Parameter civAddress: CI-V bus address (default: **0xB6**)
    /// - Returns: RadioDefinition for IC-7300MK2
    public static func ic7300MK2(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-7300MK2",
            defaultBaudRate: 115200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic7300MK2,
            civAddress: civAddress ?? IcomRadioModel.ic7300mk2.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic7300mk2,
                    commandSet: StandardIcomCommandSet.ic7300MK2,
                    capabilities: RadioCapabilitiesDatabase.Icom.ic7300MK2
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic7300MK2(civAddress: $0) }
        )
    }

    /// Icom IC-7300 HF/6m all-mode transceiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x94)
    /// - Returns: RadioDefinition for IC-7300
    public static func ic7300(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-7300",
            defaultBaudRate: 115200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic7300,
            civAddress: civAddress ?? IcomRadioModel.ic7300.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic7300,
                    commandSet: StandardIcomCommandSet.ic7300,
                    capabilities: RadioCapabilitiesDatabase.Icom.ic7300
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic7300(civAddress: $0) }
        )
    }

    /// Icom IC-7760 HF/6m 200W flagship SDR transceiver (2024).
    ///
    /// The IC-7760 is Icom's 2024 dual-receiver SDR flagship. Ships with
    /// CI-V default address **0xB2** (Hamlib `icom.c:588` /
    /// `ic7760.c:126`); uses the IC-7610 command set on the wire.
    /// Pre-v1.2.15 SwiftRigControl declared 0xB0 here — on a
    /// factory-default IC-7760 that address addresses nothing.
    ///
    /// - Parameter civAddress: CI-V bus address (default: **0xB2**)
    /// - Note: The default 115200 baud is for the USB CI-V port, which runs at whatever rate the host
    ///   opens it with. The radio's CI-V Baud Rate menu (4800, 9600, 19200 or Auto) governs the REMOTE
    ///   jack only, which is why Hamlib's `ic7760.c` declares 4800...19200 (Hamlib `8b35f35`). On the
    ///   REMOTE jack, pass a matching `baudRate` in `ConnectionType.serial(path:baudRate:)`.
    /// - Returns: RadioDefinition for IC-7760
    public static func ic7760(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-7760",
            defaultBaudRate: 115200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic7760,
            civAddress: civAddress ?? IcomRadioModel.ic7760.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic7760,
                    commandSet: StandardIcomCommandSet.ic7610,  // Same command set as IC-7610
                    capabilities: RadioCapabilitiesDatabase.Icom.ic7760
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic7760(civAddress: $0) }
        )
    }

    /// Icom IC-7610 HF/6m SDR transceiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x98)
    /// - Returns: RadioDefinition for IC-7610
    public static func ic7610(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-7610",
            defaultBaudRate: 115200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic7610,
            civAddress: civAddress ?? IcomRadioModel.ic7610.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic7610,
                    commandSet: StandardIcomCommandSet.ic7610,
                    capabilities: RadioCapabilitiesDatabase.Icom.ic7610
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic7610(civAddress: $0) }
        )
    }

    // MARK: - HF/VHF/UHF Multi-band Transceivers

    /// Icom IC-7100 HF/VHF/UHF all-mode transceiver with D-STAR
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x88)
    /// - Returns: RadioDefinition for IC-7100
    public static func ic7100(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-7100",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic7100,
            civAddress: civAddress ?? IcomRadioModel.ic7100.defaultCIVAddress,
            verificationStatus: .hardware,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic7100,
                    commandSet: IC7100CommandSet(),
                    capabilities: RadioCapabilitiesDatabase.Icom.ic7100
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic7100(civAddress: $0) }
        )
    }

    /// Icom IC-9700 VHF/UHF/1.2GHz all-mode transceiver with D-STAR and satellite mode
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0xA2)
    /// - Returns: RadioDefinition for IC-9700
    public static func ic9700(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-9700",
            defaultBaudRate: 19200,  // Factory default is 19200 baud
            capabilities: RadioCapabilitiesDatabase.Icom.ic9700,
            civAddress: civAddress ?? IcomRadioModel.ic9700.defaultCIVAddress,
            verificationStatus: .hardware,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic9700,
                    commandSet: IC9700CommandSet(),
                    capabilities: RadioCapabilitiesDatabase.Icom.ic9700
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic9700(civAddress: $0) }
        )
    }

    /// Icom IC-705 portable HF/VHF/UHF transceiver with D-STAR
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0xA4)
    /// - Returns: RadioDefinition for IC-705
    public static func ic705(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-705",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic705,
            civAddress: civAddress ?? IcomRadioModel.ic705.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic705,
                    commandSet: IC7100CommandSet.ic705,
                    capabilities: RadioCapabilitiesDatabase.Icom.ic705
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic705(civAddress: $0) }
        )
    }

    /// Icom IC-703 Portable HF/6m QRP transceiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x68)
    /// - Returns: RadioDefinition for IC-703
    public static func ic703(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-703",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic703,
            civAddress: civAddress ?? IcomRadioModel.ic703.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic703,
                    commandSet: StandardIcomCommandSet.ic703,
                    capabilities: RadioCapabilitiesDatabase.Icom.ic703
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic703(civAddress: $0) }
        )
    }

    // MARK: - Legacy HF/VHF/UHF Mobile Transceivers

    /// Icom IC-706 HF/6m/2m mobile transceiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x48)
    /// - Returns: RadioDefinition for IC-706
    public static func ic706(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-706",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic706,
            civAddress: civAddress ?? IcomRadioModel.ic706.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic706,
                    commandSet: IC706CommandSet.ic706,
                    capabilities: RadioCapabilitiesDatabase.Icom.ic706
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic706(civAddress: $0) }
        )
    }

    /// Icom IC-706MKII HF/6m/2m mobile transceiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x4E)
    /// - Returns: RadioDefinition for IC-706MKII
    public static func ic706MKII(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-706MKII",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic706MKII,
            civAddress: civAddress ?? IcomRadioModel.ic706mkii.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic706mkii,
                    commandSet: IC706CommandSet.ic706MKII,
                    capabilities: RadioCapabilitiesDatabase.Icom.ic706MKII
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic706MKII(civAddress: $0) }
        )
    }

    /// Icom IC-706MKIIG HF/VHF/UHF mobile transceiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x58)
    /// - Returns: RadioDefinition for IC-706MKIIG
    public static func ic706MKIIG(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-706MKIIG",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic706MKIIG,
            civAddress: civAddress ?? IcomRadioModel.ic706mkiig.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic706mkiig,
                    commandSet: IC706CommandSet.ic706MKIIG,
                    capabilities: RadioCapabilitiesDatabase.Icom.ic706MKIIG
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic706MKIIG(civAddress: $0) }
        )
    }

    /// Icom IC-7000 HF/VHF/UHF mobile transceiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x70)
    /// - Returns: RadioDefinition for IC-7000
    public static func ic7000(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-7000",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.ic7000,
            civAddress: civAddress ?? IcomRadioModel.ic7000.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .ic7000,
                    commandSet: StandardIcomCommandSet.ic7000,
                    capabilities: RadioCapabilitiesDatabase.Icom.ic7000
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.ic7000(civAddress: $0) }
        )
    }

    // Removed: the IC-9000 factory (no such Icom product
    // exists — the entry conflated the IC-910H and IC-9100)
    // and the IC-2820H factory (real product, but exposes only
    // a cloning / packet-TNC interface, not CAT control over
    // CI-V). See CHANGELOG.md 2026-05-28 for the audit notes.
}
