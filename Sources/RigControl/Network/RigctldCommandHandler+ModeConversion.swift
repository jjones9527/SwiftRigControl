import Foundation

// Mode names, passbands and the IC-9100 / IC-910H passband rule, moved out of
// RigctldCommandHandler.swift to keep it under the 500-line cap.
// No behaviour change.

extension RigctldCommandHandler {

    /// Whether `M` / `X` pass their passband to the radio: the IC-9100 and
    /// IC-910H, whose mode set follows Hamlib's passband rule
    /// (`IcomCIVProtocol+HamlibPassband.swift`), and the IC-9700 in satellite
    /// mode, where the B / Sub mode set does
    /// (`IcomCIVProtocol+SatelliteModeMode.swift`; its other mode sets ignore
    /// the passband). Every other radio keeps the mode set it had and ignores
    /// the passband.
    func followsHamlibPassband() async -> Bool {
        guard let icom = await rigController.rawProtocol as? IcomCIVProtocol else { return false }
        if icom.radioModel == .ic9700 { return await icom.isSatelliteModeRouting }
        return IcomCIVProtocol.hamlibPassbandModels.contains(icom.radioModel)
    }


    // MARK: - Mode Conversion

    func parseMode(_ modeStr: String) throws -> Mode {
        let normalized = modeStr.uppercased()

        // Hamlib's mode_str[] (misc.c:460-480) also accepts the dashed
        // spellings: CW-R, RTTY-R, LSB-D, USB-D and FM-D. It prints PKTFM
        // as FM-D, so newer clients echo that back. We still print PKTFM,
        // which every Hamlib version parses. AM-D / PKTAM is .dataAM
        // (misc.c:463, 490).
        switch normalized {
        case "LSB": return .lsb
        case "USB": return .usb
        case "CW", "CWL": return .cw
        case "CWR", "CW-R", "CWU": return .cwR
        case "AM": return .am
        case "AMN", "AM-N": return .amN
        case "FM": return .fm
        case "FMN": return .fmN
        case "WFM": return .wfm
        case "RTTY", "RTTYL": return .rtty
        case "RTTYR", "RTTY-R", "RTTYU": return .rttyR
        case "PKTLSB", "LSB-D", "DATA-LSB", "DATALSB": return .dataLSB
        case "PKTUSB", "USB-D", "DATA-USB", "DATAUSB": return .dataUSB
        case "PKTFM", "FM-D", "DATA-FM", "DATAFM": return .dataFM
        case "PKTFMN", "DATA-FMN", "DATA-FM-N", "DATAFMN": return .dataFMN
        case "PKTAM", "AM-D", "DATA-AM", "DATAAM": return .dataAM
        case "C4FM": return .c4fm
        case "D-STAR", "DSTAR", "DV": return .dstar
        // misc.c:475-512 (rig_strrmode names).
        case "PSK": return .psk
        case "PSKR", "PSK-R": return .pskR
        case "AMS", "AM-S": return .amSync
        case "P25": return .p25
        case "DPMR": return .dpmr
        case "NXDN-VN", "NXDNVN": return .nxdnVN
        case "NXDN-N", "NXDNN": return .nxdnN
        case "DCR": return .dcr
        // IC-F8101 DATA profiles; D1 is the ordinary DATA mode.
        case "USBD1": return .dataUSB
        case "LSBD1": return .dataLSB
        case "USBD2": return .dataUSB2
        case "USBD3": return .dataUSB3
        case "LSBD2": return .dataLSB2
        case "LSBD3": return .dataLSB3
        default:
            throw RigError.invalidParameter("Unknown mode: \(modeStr)")
        }
    }

    func formatMode(_ mode: Mode) -> String {
        switch mode {
        case .lsb: return "LSB"
        case .usb: return "USB"
        case .cw: return "CW"
        case .cwR: return "CWR"
        case .am: return "AM"
        case .amN: return "AMN"
        case .fm: return "FM"
        case .fmN: return "FMN"
        case .wfm: return "WFM"
        case .rtty: return "RTTY"
        case .rttyR: return "RTTYR"
        case .dataLSB: return "PKTLSB"
        case .dataUSB: return "PKTUSB"
        case .dataFM: return "PKTFM"
        case .dataFMN: return "PKTFMN"
        case .dataAM: return "PKTAM"
        case .c4fm: return "C4FM"
        case .dstar: return "D-STAR"
        case .psk: return "PSK"
        case .pskR: return "PSKR"
        case .amSync: return "AMS"
        case .p25: return "P25"
        case .dpmr: return "DPMR"
        case .nxdnVN: return "NXDN-VN"
        case .nxdnN: return "NXDN-N"
        case .dcr: return "DCR"
        case .dataUSB2: return "USBD2"
        case .dataUSB3: return "USBD3"
        case .dataLSB2: return "LSBD2"
        case .dataLSB3: return "LSBD3"
        }
    }

    /// The passband `m` reports: the radio's actual filter width where the
    /// backend can read it (Icom `0x1A 0x03`, as Hamlib `icom_get_mode`
    /// does for the current VFO, `icom.c:2804-2823`; Elecraft `FW` / `BW`,
    /// as `k2_get_mode` / `k3_get_mode` do, ElecraftProtocol+Passband), else
    /// the nominal width for the mode.
    ///
    /// An Elecraft read error fails the command, as it fails Hamlib's
    /// `get_mode`.
    func passband(for mode: Mode, vfo: VFO) async throws -> Int {
        if let elecraft = await rigController.rawProtocol as? ElecraftProtocol {
            return try await elecraft.readPassband(vfo: vfo)
        }
        // The radio reports the width of the selected receiver only;
        // Hamlib uses its cache for any other VFO (`icom.c:2812-2821`).
        if vfo.isSameReceiver(as: await rigController.lastSelectedVFO()),
           let icom = await rigController.rawProtocol as? IcomCIVProtocol,
           let width = try? await icom.getPassband(for: mode) {
            return width
        }
        return defaultPassband(for: mode)
    }

    func defaultPassband(for mode: Mode) -> Int {
        // Return typical passband widths for each mode
        switch mode {
        case .lsb, .usb: return 2400
        case .cw, .cwR: return 500
        case .am: return 6000
        case .amN: return 3000
        case .fm: return 15000
        case .fmN: return 10000
        case .wfm: return 150000
        case .rtty, .rttyR: return 500
        case .dataLSB, .dataUSB: return 2400
        case .dataFM: return 15000
        case .dataFMN: return 10000
        case .dataAM: return 6000
        case .c4fm: return 12500
        case .dstar: return 6000
        case .psk, .pskR: return 500
        case .amSync: return 6000
        case .p25, .dpmr, .nxdnN, .dcr: return 12500
        case .nxdnVN: return 6250
        case .dataUSB2, .dataUSB3, .dataLSB2, .dataLSB3: return 2400
        }
    }
}
