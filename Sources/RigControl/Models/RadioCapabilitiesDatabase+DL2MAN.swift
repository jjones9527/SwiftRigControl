import Foundation

extension RadioCapabilitiesDatabase.DL2MAN {
    private static let modes: Set<Mode> = [.lsb, .usb, .cw, .am, .fm]

    private static func band(_ low: UInt64, _ high: UInt64, _ name: String) -> DetailedFrequencyRange {
        DetailedFrequencyRange(min: low, max: high, modes: modes, canTransmit: true, bandName: name)
    }

    /// DL2MAN (tr)uSDX, from Hamlib `trusdx.c` (region 2 transmit ranges, 0.5–5 W).
    public static let truSDX = RigCapabilities(
        hasVFOB: false,
        hasSplit: false,
        powerControl: false,
        maxPower: 5,
        supportedModes: modes,
        frequencyRange: FrequencyRange(min: 3_500_000, max: 29_700_000),
        detailedFrequencyRanges: [
            band(3_500_000, 3_999_999, "80m"),
            band(5_250_000, 5_450_000, "60m"),
            band(7_000_000, 7_300_000, "40m"),
            band(10_100_000, 10_150_000, "30m"),
            band(14_000_000, 14_350_000, "20m"),
            band(18_068_000, 18_168_000, "17m"),
            band(21_000_000, 21_450_000, "15m"),
            band(24_890_000, 24_990_000, "12m"),
            band(28_000_000, 29_700_000, "10m"),
        ],
        hasDualReceiver: false,
        hasATU: false,
        supportsSignalStrength: false,
        supportsRIT: false,
        supportsXIT: false,
        availableTuningSteps: [1]
    )
}
