import Foundation

// Icom receiver radio definitions: IC-R75, IC-R8600, IC-R9500, IC-R30, IC-R6, IC-R20, IC-R7100, IC-RX7.

extension RadioDefinition.Icom {

    // MARK: - Receivers

    /// Icom IC-R75 HF communications receiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x5A)
    /// - Returns: RadioDefinition for IC-R75
    public static func icR75(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-R75",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.icR75,
            civAddress: civAddress ?? IcomRadioModel.icr75.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .icr75,
                    commandSet: StandardIcomCommandSet.icR75,
                    capabilities: RadioCapabilitiesDatabase.Icom.icR75
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.icR75(civAddress: $0) }
        )
    }

    /// Icom IC-R8600 wideband communications receiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x96)
    /// - Returns: RadioDefinition for IC-R8600
    public static func icR8600(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-R8600",
            defaultBaudRate: 115200,
            capabilities: RadioCapabilitiesDatabase.Icom.icR8600,
            civAddress: civAddress ?? IcomRadioModel.icr8600.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .icr8600,
                    commandSet: StandardIcomCommandSet.icR8600,
                    capabilities: RadioCapabilitiesDatabase.Icom.icR8600
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.icR8600(civAddress: $0) }
        )
    }

    /// Icom IC-R9500 professional wideband communications receiver
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x72)
    /// - Returns: RadioDefinition for IC-R9500
    public static func icR9500(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-R9500",
            defaultBaudRate: 1200,
            capabilities: RadioCapabilitiesDatabase.Icom.icR9500,
            civAddress: civAddress ?? IcomRadioModel.icr9500.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .icr9500,
                    commandSet: StandardIcomCommandSet.icR9500,
                    capabilities: RadioCapabilitiesDatabase.Icom.icR9500
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.icR9500(civAddress: $0) }
        )
    }

    /// Icom IC-R30 wideband digital handheld receiver (2018).
    /// 100 kHz–3.3 GHz coverage; receiver only — `setPTT` and
    /// `setPower` will be rejected by the radio.
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x9C)
    /// - Returns: RadioDefinition for IC-R30
    public static func icR30(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-R30",
            defaultBaudRate: 9600,
            capabilities: RadioCapabilitiesDatabase.Icom.icR30,
            civAddress: civAddress ?? IcomRadioModel.icr30.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .icr30,
                    commandSet: StandardIcomCommandSet.icR30,
                    capabilities: RadioCapabilitiesDatabase.Icom.icR30
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.icR30(civAddress: $0) }
        )
    }

    // MARK: - v1.2.0 Group D — receivers + specialty

    /// Icom IC-R6 compact handheld wideband receiver (~2009)
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x7E)
    /// - Returns: RadioDefinition for IC-R6
    public static func icR6(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-R6",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.icR6,
            civAddress: civAddress ?? IcomRadioModel.icr6.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .icr6,
                    commandSet: StandardIcomCommandSet.icR6,
                    capabilities: RadioCapabilitiesDatabase.Icom.icR6
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.icR6(civAddress: $0) }
        )
    }

    /// Icom IC-R20 dual-VFO handheld wideband receiver (~2004)
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x6C)
    /// - Returns: RadioDefinition for IC-R20
    public static func icR20(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-R20",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.icR20,
            civAddress: civAddress ?? IcomRadioModel.icr20.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .icr20,
                    commandSet: StandardIcomCommandSet.icR20,
                    capabilities: RadioCapabilitiesDatabase.Icom.icR20
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.icR20(civAddress: $0) }
        )
    }

    /// Icom IC-R7100 VHF/UHF communications receiver (1993)
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x34)
    /// - Returns: RadioDefinition for IC-R7100
    ///
    /// Note: 1200 baud only per Hamlib `icr7000.c`.
    public static func icR7100(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-R7100",
            defaultBaudRate: 1200,
            capabilities: RadioCapabilitiesDatabase.Icom.icR7100,
            civAddress: civAddress ?? IcomRadioModel.icr7100.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .icr7100,
                    commandSet: StandardIcomCommandSet.icR7100,
                    capabilities: RadioCapabilitiesDatabase.Icom.icR7100
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.icR7100(civAddress: $0) }
        )
    }

    /// Icom IC-RX7 compact handheld wideband receiver (2007)
    ///
    /// - Parameter civAddress: CI-V bus address (default: 0x78)
    /// - Returns: RadioDefinition for IC-RX7
    public static func icRX7(civAddress: UInt8? = nil) -> RadioDefinition {
        RadioDefinition(
            manufacturer: .icom,
            model: "IC-RX7",
            defaultBaudRate: 19200,
            capabilities: RadioCapabilitiesDatabase.Icom.icRX7,
            civAddress: civAddress ?? IcomRadioModel.icrx7.defaultCIVAddress,
            protocolFactory: { transport in
                IcomCIVProtocol(
                    transport: transport,
                    civAddress: civAddress,
                    radioModel: .icrx7,
                    commandSet: StandardIcomCommandSet.icRX7,
                    capabilities: RadioCapabilitiesDatabase.Icom.icRX7
                )
            },
            civAddressRebuilder: { RadioDefinition.Icom.icRX7(civAddress: $0) }
        )
    }

}
