import Foundation

extension RadioCapabilitiesDatabase.QRPLabs {
    /// QMX five-band SDR transceiver. Hamlib's QMX backend exposes the
    /// 4–14 MHz CAT tuning span with SSB, AM, CW/CW-R and the FSK modes as
    /// PKTUSB/PKTLSB (`QMX_ALL_MODES`, `qmx.c:33`, upstream master c615128f2).
    public static let qmx = RigCapabilities(
        hasVFOB: true,
        hasSplit: true,
        powerControl: false,
        maxPower: 6,
        supportedModes: [.lsb, .usb, .cw, .cwR, .am, .dataUSB, .dataLSB],
        frequencyRange: FrequencyRange(min: 4_000_000, max: 14_000_000),
        detailedFrequencyRanges: [
            DetailedFrequencyRange(min: 4_000_000, max: 14_000_000,
                                   modes: [.lsb, .usb, .cw, .cwR, .am, .dataUSB, .dataLSB],
                                   canTransmit: true)
        ],
        hasDualReceiver: false,
        hasATU: false,
        supportsSignalStrength: false,
        supportsRIT: false,
        supportsXIT: false,
        supportsRFPowerMeter: true,
        supportsSWRMeter: true
    )
}
