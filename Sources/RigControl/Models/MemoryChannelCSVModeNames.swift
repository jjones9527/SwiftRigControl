import Foundation

// Mode names for MemoryChannelSet+CSV.swift (CHIRP generic CSV).

/// CHIRP mode names and their ``Mode`` counterparts.
enum CSVModeNames {

    /// Export: the CHIRP name for `mode`.
    static func name(for mode: Mode) -> String {
        switch mode {
        case .lsb, .dataLSB, .dataLSB2, .dataLSB3: return "LSB"
        case .usb, .dataUSB, .dataUSB2, .dataUSB3: return "USB"
        case .cw: return "CW"
        case .cwR: return "CWR"
        case .fm, .dataFM: return "FM"
        case .fmN, .dataFMN: return "NFM"
        case .wfm: return "WFM"
        case .am, .dataAM, .amSync: return "AM"
        case .amN: return "NAM"
        case .rtty: return "RTTY"
        case .rttyR: return "RTTYR"
        case .c4fm: return "DN"
        case .dstar: return "DV"
        case .p25: return "P25"
        case .psk, .pskR, .dpmr, .nxdnVN, .nxdnN, .dcr: return "DIG"
        }
    }

    /// Import: the mode for a CHIRP name, and a warning when approximated.
    static func mode(for name: String) -> (Mode, String?)? {
        switch name.uppercased() {
        case "LSB": return (.lsb, nil)
        case "USB": return (.usb, nil)
        case "CW": return (.cw, nil)
        case "CWR": return (.cwR, nil)
        case "FM": return (.fm, nil)
        case "NFM": return (.fmN, nil)
        case "WFM": return (.wfm, nil)
        case "AM": return (.am, nil)
        case "NAM": return (.amN, nil)
        case "RTTY", "FSK": return (.rtty, nil)
        case "RTTYR", "FSKR": return (.rttyR, nil)
        case "DN": return (.c4fm, nil)
        case "DV": return (.dstar, nil)
        case "P25": return (.p25, nil)
        case "DIG": return (.dataUSB, "Mode DIG imported as DATA-USB")
        case "PKT": return (.dataFM, "Mode PKT imported as DATA-FM")
        case "NCW": return (.cw, "Mode NCW imported as CW (narrow filter dropped)")
        case "NCWR": return (.cwR, "Mode NCWR imported as CW-R (narrow filter dropped)")
        default: return nil
        }
    }
}
