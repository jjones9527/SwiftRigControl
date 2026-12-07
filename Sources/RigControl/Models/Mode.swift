import Foundation

/// Represents operating modes supported by amateur radio transceivers.
///
/// Different modes are used for different types of communication:
/// - Voice modes: AM, FM, SSB (USB/LSB)
/// - Digital modes: RTTY, PSK, FT8 (typically use USB or DATA-USB)
/// - Morse code: CW
///
/// New cases are added in minor releases as radios gain modes (v1.3.0
/// added `amN`, `dataFMN`, `c4fm` and `dstar`; v1.5.0 added `psk`, `pskR`,
/// `amSync`, the receivers' digital voice modes and the IC-F8101's second
/// and third DATA profiles). Keep a `default` arm in any `switch` over `Mode`.
public enum Mode: String, Sendable, Codable, CaseIterable {
    /// Lower Side Band (voice, primarily HF below 10 MHz)
    case lsb = "LSB"

    /// Upper Side Band (voice, primarily HF above 10 MHz)
    case usb = "USB"

    /// Continuous Wave (Morse code)
    case cw = "CW"

    /// CW Reverse (Morse code with reversed sideband)
    case cwR = "CW-R"

    /// Frequency Modulation (voice, VHF/UHF)
    case fm = "FM"

    /// Narrow FM (voice, VHF/UHF, typically for repeaters)
    case fmN = "FM-N"

    /// Wide FM (voice, typically for broadcast reception)
    case wfm = "WFM"

    /// Amplitude Modulation (voice, primarily HF)
    case am = "AM"

    /// Narrow Amplitude Modulation
    case amN = "AM-N"

    /// Radio Teletype (digital)
    case rtty = "RTTY"

    /// RTTY Reverse
    case rttyR = "RTTY-R"

    /// Digital mode (USB-based, for FT8, PSK31, etc.)
    case dataUSB = "DATA-USB"

    /// Digital mode (LSB-based)
    case dataLSB = "DATA-LSB"

    /// Digital FM
    case dataFM = "DATA-FM"

    /// Narrow digital FM
    case dataFMN = "DATA-FM-N"

    /// Digital AM: AM with the radio's DATA (packet) input selected.
    /// Hamlib `RIG_MODE_PKTAM`, named `AM-D` / `PKTAM` by rigctld.
    case dataAM = "DATA-AM"

    /// Yaesu System Fusion C4FM digital voice
    case c4fm = "C4FM"

    /// D-STAR digital voice (DV).
    case dstar = "D-STAR"

    /// PSK, upper sideband: the radio's own PSK31/63 decoder (Icom IC-7600,
    /// IC-7610, IC-7760, IC-7800, IC-7850/7851). Hamlib `RIG_MODE_PSK`.
    case psk = "PSK"

    /// PSK, lower sideband. Hamlib `RIG_MODE_PSKR`.
    case pskR = "PSK-R"

    /// Synchronous AM (Icom IC-R75, IC-R9500). Hamlib `RIG_MODE_AMS`.
    case amSync = "AM-S"

    /// APCO Project 25 digital voice (receive only: IC-R30, IC-R8600).
    /// Hamlib `RIG_MODE_P25`.
    case p25 = "P25"

    /// dPMR digital voice (receive only: IC-R30, IC-R8600). Hamlib `RIG_MODE_DPMR`.
    case dpmr = "DPMR"

    /// NXDN-VN (very narrow, 6.25 kHz) digital voice (receive only: IC-R30,
    /// IC-R8600). Hamlib `RIG_MODE_NXDNVN`.
    case nxdnVN = "NXDN-VN"

    /// NXDN-N (narrow, 12.5 kHz) digital voice (receive only: IC-R30,
    /// IC-R8600). Hamlib `RIG_MODE_NXDN_N`.
    case nxdnN = "NXDN-N"

    /// DCR (Digital Convenience Radio) digital voice (receive only: IC-R30,
    /// IC-R8600). Hamlib `RIG_MODE_DCR`.
    case dcr = "DCR"

    /// Second USB DATA profile on the Icom IC-F8101 (`USBD2`). The first
    /// profile is ``dataUSB`` (`USBD1`).
    case dataUSB2 = "DATA-USB2"

    /// Third USB DATA profile on the Icom IC-F8101 (`USBD3`).
    case dataUSB3 = "DATA-USB3"

    /// Second LSB DATA profile on the Icom IC-F8101 (`LSBD2`). The first
    /// profile is ``dataLSB`` (`LSBD1`).
    case dataLSB2 = "DATA-LSB2"

    /// Third LSB DATA profile on the Icom IC-F8101 (`LSBD3`).
    case dataLSB3 = "DATA-LSB3"
}
