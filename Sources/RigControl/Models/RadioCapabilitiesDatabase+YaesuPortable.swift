import Foundation

// Yaesu portable and mobile all-mode radios: FT-817/818, FT-857/857D, FT-897/897D.

extension RadioCapabilitiesDatabase.Yaesu {

    /// Yaesu FT-817 - Portable QRP HF/VHF/UHF transceiver
    public static let ft817 = RigCapabilities(
        hasVFOB: true,
        hasSplit: true,  // ft817_set_split_vfo / get_split_vfo (ft817.c:1997, 1001)
        powerControl: true,
        maxPower: 5,  // QRP - 5 watts max
        supportedModes: [.lsb, .usb, .cw, .am, .fm, .fmN, .dataUSB, .dataLSB],
        frequencyRange: FrequencyRange(min: 100_000, max: 470_000_000),
        detailedFrequencyRanges: [
            // General coverage receive
            DetailedFrequencyRange(min: 100_000, max: 1_799_999, modes: [.lsb, .usb, .cw, .am], canTransmit: false),
            // Amateur bands
            DetailedFrequencyRange(min: 1_800_000, max: 2_000_000, modes: [.lsb, .cw, .dataLSB], canTransmit: true, bandName: "160m"),
            DetailedFrequencyRange(min: 2_000_001, max: 3_499_999, modes: [.lsb, .usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 3_500_000, max: 4_000_000, modes: [.lsb, .cw, .dataLSB], canTransmit: true, bandName: "80m"),
            DetailedFrequencyRange(min: 4_000_001, max: 6_999_999, modes: [.lsb, .usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 7_000_000, max: 7_300_000, modes: [.lsb, .cw, .dataLSB], canTransmit: true, bandName: "40m"),
            DetailedFrequencyRange(min: 7_300_001, max: 10_099_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 10_100_000, max: 10_150_000, modes: [.cw, .usb, .dataUSB], canTransmit: true, bandName: "30m"),
            DetailedFrequencyRange(min: 10_150_001, max: 13_999_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 14_000_000, max: 14_350_000, modes: [.usb, .cw, .dataUSB], canTransmit: true, bandName: "20m"),
            DetailedFrequencyRange(min: 14_350_001, max: 18_067_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 18_068_000, max: 18_168_000, modes: [.usb, .cw, .dataUSB], canTransmit: true, bandName: "17m"),
            DetailedFrequencyRange(min: 18_168_001, max: 20_999_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 21_000_000, max: 21_450_000, modes: [.usb, .cw, .dataUSB], canTransmit: true, bandName: "15m"),
            DetailedFrequencyRange(min: 21_450_001, max: 24_889_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 24_890_000, max: 24_990_000, modes: [.usb, .cw, .dataUSB], canTransmit: true, bandName: "12m"),
            DetailedFrequencyRange(min: 24_990_001, max: 27_999_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 28_000_000, max: 29_700_000, modes: [.usb, .cw, .am, .fm, .dataUSB], canTransmit: true, bandName: "10m"),
            DetailedFrequencyRange(min: 29_700_001, max: 49_999_999, modes: [.usb, .fm, .am], canTransmit: false),
            DetailedFrequencyRange(min: 50_000_000, max: 54_000_000, modes: [.usb, .cw, .fm, .dataUSB], canTransmit: true, bandName: "6m"),
            DetailedFrequencyRange(min: 54_000_001, max: 143_999_999, modes: [.usb, .fm, .am], canTransmit: false),
            DetailedFrequencyRange(min: 144_000_000, max: 148_000_000, modes: [.usb, .cw, .fm, .fmN, .dataUSB], canTransmit: true, bandName: "2m"),
            DetailedFrequencyRange(min: 148_000_001, max: 429_999_999, modes: [.fm, .am], canTransmit: false),
            DetailedFrequencyRange(min: 430_000_000, max: 450_000_000, modes: [.usb, .fm, .fmN, .dataUSB], canTransmit: true, bandName: "70cm"),
            DetailedFrequencyRange(min: 450_000_001, max: 470_000_000, modes: [.fm, .am], canTransmit: false),
        ],
        hasDualReceiver: false,
        hasATU: false,
        supportsSignalStrength: true,
        supportsCTCSS: true,
        supportsDCS: true,
        supportsDuplex: true,
        availableTuningSteps: [1, 5, 10, 100, 500, 1000, 5000, 6250, 10000, 12500, 20000, 25000, 50000, 100000],
        supportsRFPowerMeter: true,
        supportsSWRMeter: true,
        supportsALCMeter: true,
        supportedVFOOperations: [.toggle],  // ft8x7_vfo_op: RIG_OP_TOGGLE only
        supportedFunctions: [.dcsSquelch, .ctcssSquelch, .ctcssTone, .lock]  // write-only, Hamlib set_func
    )

    // MARK: - More Yaesu Radios

    /// Yaesu FT-818 - Portable QRP HF/VHF/UHF transceiver (successor to FT-817)
    public static let ft818 = RigCapabilities(
        hasVFOB: true,
        hasSplit: true,
        powerControl: true,
        maxPower: 6,  // 6W HF/6m/2m, 5W 70cm (2W on battery)
        supportedModes: [.lsb, .usb, .cw, .rtty, .am, .fm, .fmN, .dataUSB, .dataLSB, .dataFM],
        frequencyRange: FrequencyRange(min: 100_000, max: 470_000_000),
        detailedFrequencyRanges: [
            // General coverage receive
            DetailedFrequencyRange(
                min: 100_000, max: 1_799_999, modes: [.lsb, .usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 1_800_000, max: 2_000_000, modes: [.lsb, .cw, .rtty, .dataLSB], canTransmit: true,
                bandName: "160m"),
            DetailedFrequencyRange(
                min: 2_000_001, max: 3_499_999, modes: [.lsb, .usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 3_500_000, max: 4_000_000, modes: [.lsb, .cw, .rtty, .dataLSB], canTransmit: true,
                bandName: "80m"),
            DetailedFrequencyRange(
                min: 4_000_001, max: 6_999_999, modes: [.lsb, .usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 7_000_000, max: 7_300_000, modes: [.lsb, .cw, .rtty, .dataLSB], canTransmit: true,
                bandName: "40m"),
            DetailedFrequencyRange(
                min: 7_300_001, max: 10_099_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 10_100_000, max: 10_150_000, modes: [.cw, .usb, .dataUSB], canTransmit: true,
                bandName: "30m"),
            DetailedFrequencyRange(
                min: 10_150_001, max: 13_999_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 14_000_000, max: 14_350_000, modes: [.usb, .cw, .rtty, .dataUSB], canTransmit: true,
                bandName: "20m"),
            DetailedFrequencyRange(
                min: 14_350_001, max: 18_067_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 18_068_000, max: 18_168_000, modes: [.usb, .cw, .rtty, .dataUSB], canTransmit: true,
                bandName: "17m"),
            DetailedFrequencyRange(
                min: 18_168_001, max: 20_999_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 21_000_000, max: 21_450_000, modes: [.usb, .cw, .rtty, .dataUSB], canTransmit: true,
                bandName: "15m"),
            DetailedFrequencyRange(
                min: 21_450_001, max: 24_889_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 24_890_000, max: 24_990_000, modes: [.usb, .cw, .rtty, .dataUSB], canTransmit: true,
                bandName: "12m"),
            DetailedFrequencyRange(
                min: 24_990_001, max: 27_999_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 28_000_000, max: 29_700_000, modes: [.usb, .cw, .am, .fm, .dataUSB, .dataFM],
                canTransmit: true, bandName: "10m"),
            DetailedFrequencyRange(
                min: 29_700_001, max: 49_999_999, modes: [.usb, .fm, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 50_000_000, max: 54_000_000, modes: [.usb, .cw, .fm, .dataUSB, .dataFM],
                canTransmit: true, bandName: "6m"),
            DetailedFrequencyRange(
                min: 54_000_001, max: 143_999_999, modes: [.fm, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 144_000_000, max: 148_000_000, modes: [.usb, .cw, .fm, .fmN, .dataUSB, .dataFM],
                canTransmit: true, bandName: "2m"),
            DetailedFrequencyRange(
                min: 148_000_001, max: 429_999_999, modes: [.fm, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 430_000_000, max: 450_000_000, modes: [.usb, .cw, .fm, .fmN, .dataUSB, .dataFM],
                canTransmit: true, bandName: "70cm"),
            DetailedFrequencyRange(
                min: 450_000_001, max: 470_000_000, modes: [.fm, .am], canTransmit: false),
        ],
        hasDualReceiver: false,
        hasATU: false,
        supportsSignalStrength: true,
        requiresVFOSelection: false,
        requiresModeFilter: true,
        supportsSWRMeter: true,
        supportsALCMeter: true,
        supportedVFOOperations: [.toggle],  // ft8x7_vfo_op: RIG_OP_TOGGLE only
        supportedFunctions: [.ctcssSquelch, .ctcssTone, .lock]  // write-only, Hamlib set_func
    )

    /// Yaesu FT-857 - HF/VHF/UHF 100W compact mobile transceiver
    ///
    /// Non-D version (pre-D-STAR). Predecessor to the FT-857D.
    public static let ft857 = RigCapabilities(
        hasVFOB: true,
        hasSplit: true,
        powerControl: true,
        maxPower: 100,  // 100W HF/6m, 50W 2m, 20W 70cm
        supportedModes: [.lsb, .usb, .cw, .cwR, .rtty, .am, .fm, .fmN, .dataUSB, .dataLSB, .dataFM],
        frequencyRange: FrequencyRange(min: 100_000, max: 450_000_000),
        detailedFrequencyRanges: [
            DetailedFrequencyRange(
                min: 100_000, max: 1_799_999, modes: [.lsb, .usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 1_800_000, max: 2_000_000, modes: [.lsb, .cw, .cwR, .rtty], canTransmit: true,
                bandName: "160m"),
            DetailedFrequencyRange(
                min: 2_000_001, max: 3_499_999, modes: [.lsb, .usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 3_500_000, max: 4_000_000, modes: [.lsb, .cw, .cwR, .rtty], canTransmit: true,
                bandName: "80m"),
            DetailedFrequencyRange(
                min: 4_000_001, max: 6_999_999, modes: [.lsb, .usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 7_000_000, max: 7_300_000, modes: [.lsb, .cw, .cwR, .rtty], canTransmit: true,
                bandName: "40m"),
            DetailedFrequencyRange(
                min: 7_300_001, max: 10_099_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 10_100_000, max: 10_150_000, modes: [.cw, .cwR, .usb, .dataUSB], canTransmit: true,
                bandName: "30m"),
            DetailedFrequencyRange(
                min: 10_150_001, max: 13_999_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 14_000_000, max: 14_350_000, modes: [.usb, .cw, .cwR, .rtty, .dataUSB],
                canTransmit: true, bandName: "20m"),
            DetailedFrequencyRange(
                min: 14_350_001, max: 18_067_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 18_068_000, max: 18_168_000, modes: [.usb, .cw, .cwR, .rtty, .dataUSB],
                canTransmit: true, bandName: "17m"),
            DetailedFrequencyRange(
                min: 18_168_001, max: 20_999_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 21_000_000, max: 21_450_000, modes: [.usb, .cw, .cwR, .rtty, .dataUSB],
                canTransmit: true, bandName: "15m"),
            DetailedFrequencyRange(
                min: 21_450_001, max: 24_889_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 24_890_000, max: 24_990_000, modes: [.usb, .cw, .cwR, .rtty, .dataUSB],
                canTransmit: true, bandName: "12m"),
            DetailedFrequencyRange(
                min: 24_990_001, max: 27_999_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 28_000_000, max: 29_700_000, modes: [.usb, .cw, .cwR, .am, .fm, .dataUSB, .dataFM],
                canTransmit: true, bandName: "10m"),
            DetailedFrequencyRange(
                min: 29_700_001, max: 49_999_999, modes: [.usb, .fm, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 50_000_000, max: 54_000_000, modes: [.usb, .cw, .cwR, .fm, .dataUSB, .dataFM],
                canTransmit: true, bandName: "6m"),
            DetailedFrequencyRange(
                min: 54_000_001, max: 143_999_999, modes: [.fm, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 144_000_000, max: 148_000_000, modes: [.usb, .cw, .cwR, .fm, .fmN, .dataUSB, .dataFM],
                canTransmit: true, bandName: "2m"),
            DetailedFrequencyRange(
                min: 148_000_001, max: 429_999_999, modes: [.fm, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 430_000_000, max: 450_000_000, modes: [.usb, .cw, .cwR, .fm, .fmN, .dataUSB, .dataFM],
                canTransmit: true, bandName: "70cm"),
        ],
        hasDualReceiver: false,
        hasATU: false,
        supportsSignalStrength: true,
        requiresVFOSelection: false,
        requiresModeFilter: false,
        supportsRFPowerMeter: true,
        supportedVFOOperations: [.toggle],  // ft8x7_vfo_op: RIG_OP_TOGGLE only
        supportedFunctions: [.dcsSquelch, .ctcssSquelch, .ctcssTone, .lock]  // write-only, Hamlib set_func
    )

    /// Yaesu FT-857D - HF/VHF/UHF 100W mobile transceiver
    public static let ft857D = RigCapabilities(
        hasVFOB: true,
        hasSplit: true,
        powerControl: true,
        maxPower: 100,  // 100W HF/6m/2m, 50W 70cm
        supportedModes: [.lsb, .usb, .cw, .rtty, .am, .fm, .fmN, .dataUSB, .dataLSB],
        frequencyRange: FrequencyRange(min: 100_000, max: 470_000_000),
        detailedFrequencyRanges: [
            // HF bands
            DetailedFrequencyRange(min: 100_000, max: 1_799_999, modes: [.lsb, .usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 1_800_000, max: 2_000_000, modes: [.lsb, .cw, .rtty, .dataLSB], canTransmit: true, bandName: "160m"),
            DetailedFrequencyRange(min: 2_000_001, max: 3_499_999, modes: [.lsb, .usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 3_500_000, max: 4_000_000, modes: [.lsb, .cw, .rtty, .dataLSB], canTransmit: true, bandName: "80m"),
            DetailedFrequencyRange(min: 4_000_001, max: 6_999_999, modes: [.lsb, .usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 7_000_000, max: 7_300_000, modes: [.lsb, .cw, .rtty, .dataLSB], canTransmit: true, bandName: "40m"),
            DetailedFrequencyRange(min: 7_300_001, max: 10_099_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 10_100_000, max: 10_150_000, modes: [.cw, .usb, .dataUSB], canTransmit: true, bandName: "30m"),
            DetailedFrequencyRange(min: 10_150_001, max: 13_999_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 14_000_000, max: 14_350_000, modes: [.usb, .cw, .rtty, .dataUSB], canTransmit: true, bandName: "20m"),
            DetailedFrequencyRange(min: 14_350_001, max: 18_067_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 18_068_000, max: 18_168_000, modes: [.usb, .cw, .rtty, .dataUSB], canTransmit: true, bandName: "17m"),
            DetailedFrequencyRange(min: 18_168_001, max: 20_999_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 21_000_000, max: 21_450_000, modes: [.usb, .cw, .rtty, .dataUSB], canTransmit: true, bandName: "15m"),
            DetailedFrequencyRange(min: 21_450_001, max: 24_889_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 24_890_000, max: 24_990_000, modes: [.usb, .cw, .rtty, .dataUSB], canTransmit: true, bandName: "12m"),
            DetailedFrequencyRange(min: 24_990_001, max: 27_999_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 28_000_000, max: 29_700_000, modes: [.usb, .cw, .rtty, .am, .fm, .dataUSB], canTransmit: true, bandName: "10m"),
            DetailedFrequencyRange(min: 29_700_001, max: 49_999_999, modes: [.usb, .fm, .am], canTransmit: false),
            // 6m band
            DetailedFrequencyRange(min: 50_000_000, max: 54_000_000, modes: [.usb, .cw, .fm, .dataUSB], canTransmit: true, bandName: "6m"),
            // VHF receive
            DetailedFrequencyRange(min: 54_000_001, max: 143_999_999, modes: [.usb, .fm, .am], canTransmit: false),
            // 2m band
            DetailedFrequencyRange(min: 144_000_000, max: 148_000_000, modes: [.usb, .cw, .fm, .fmN, .dataUSB], canTransmit: true, bandName: "2m"),
            // UHF receive
            DetailedFrequencyRange(min: 148_000_001, max: 429_999_999, modes: [.fm, .am], canTransmit: false),
            // 70cm band
            DetailedFrequencyRange(min: 430_000_000, max: 450_000_000, modes: [.usb, .fm, .fmN, .dataUSB], canTransmit: true, bandName: "70cm"),
            // Upper UHF receive
            DetailedFrequencyRange(min: 450_000_001, max: 470_000_000, modes: [.fm, .am], canTransmit: false),
        ],
        hasDualReceiver: false,
        hasATU: false,  // No built-in ATU
        supportsSignalStrength: true,
        supportsCTCSS: true,
        supportsDCS: true,
        supportsDuplex: true,
        availableTuningSteps: [1, 5, 10, 100, 500, 1000, 5000, 6250, 10000, 12500, 20000, 25000, 50000, 100000],
        supportsRFPowerMeter: true,
        supportedVFOOperations: [.toggle],  // ft8x7_vfo_op: RIG_OP_TOGGLE only
        supportedFunctions: [.dcsSquelch, .ctcssSquelch, .ctcssTone, .lock]  // write-only, Hamlib set_func
    )

    /// Yaesu FT-897 - HF/VHF/UHF 100W base/portable transceiver
    ///
    /// Non-D version (pre-D-STAR). Includes internal battery tray and ATU option.
    public static let ft897 = RigCapabilities(
        hasVFOB: true,
        hasSplit: true,
        powerControl: true,
        maxPower: 100,  // 100W HF/6m, 50W 2m, 20W 70cm
        supportedModes: [.lsb, .usb, .cw, .cwR, .rtty, .am, .fm, .fmN, .dataUSB, .dataLSB, .dataFM],
        frequencyRange: FrequencyRange(min: 100_000, max: 450_000_000),
        detailedFrequencyRanges: [
            DetailedFrequencyRange(
                min: 100_000, max: 1_799_999, modes: [.lsb, .usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 1_800_000, max: 2_000_000, modes: [.lsb, .cw, .cwR, .rtty], canTransmit: true,
                bandName: "160m"),
            DetailedFrequencyRange(
                min: 2_000_001, max: 3_499_999, modes: [.lsb, .usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 3_500_000, max: 4_000_000, modes: [.lsb, .cw, .cwR, .rtty], canTransmit: true,
                bandName: "80m"),
            DetailedFrequencyRange(
                min: 4_000_001, max: 6_999_999, modes: [.lsb, .usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 7_000_000, max: 7_300_000, modes: [.lsb, .cw, .cwR, .rtty], canTransmit: true,
                bandName: "40m"),
            DetailedFrequencyRange(
                min: 7_300_001, max: 10_099_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 10_100_000, max: 10_150_000, modes: [.cw, .cwR, .usb, .dataUSB], canTransmit: true,
                bandName: "30m"),
            DetailedFrequencyRange(
                min: 10_150_001, max: 13_999_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 14_000_000, max: 14_350_000, modes: [.usb, .cw, .cwR, .rtty, .dataUSB],
                canTransmit: true, bandName: "20m"),
            DetailedFrequencyRange(
                min: 14_350_001, max: 18_067_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 18_068_000, max: 18_168_000, modes: [.usb, .cw, .cwR, .rtty, .dataUSB],
                canTransmit: true, bandName: "17m"),
            DetailedFrequencyRange(
                min: 18_168_001, max: 20_999_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 21_000_000, max: 21_450_000, modes: [.usb, .cw, .cwR, .rtty, .dataUSB],
                canTransmit: true, bandName: "15m"),
            DetailedFrequencyRange(
                min: 21_450_001, max: 24_889_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 24_890_000, max: 24_990_000, modes: [.usb, .cw, .cwR, .rtty, .dataUSB],
                canTransmit: true, bandName: "12m"),
            DetailedFrequencyRange(
                min: 24_990_001, max: 27_999_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 28_000_000, max: 29_700_000, modes: [.usb, .cw, .cwR, .am, .fm, .dataUSB, .dataFM],
                canTransmit: true, bandName: "10m"),
            DetailedFrequencyRange(
                min: 29_700_001, max: 49_999_999, modes: [.usb, .fm, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 50_000_000, max: 54_000_000, modes: [.usb, .cw, .cwR, .fm, .dataUSB, .dataFM],
                canTransmit: true, bandName: "6m"),
            DetailedFrequencyRange(
                min: 54_000_001, max: 143_999_999, modes: [.fm, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 144_000_000, max: 148_000_000, modes: [.usb, .cw, .cwR, .fm, .fmN, .dataUSB, .dataFM],
                canTransmit: true, bandName: "2m"),
            DetailedFrequencyRange(
                min: 148_000_001, max: 429_999_999, modes: [.fm, .am], canTransmit: false),
            DetailedFrequencyRange(
                min: 430_000_000, max: 450_000_000, modes: [.usb, .cw, .cwR, .fm, .fmN, .dataUSB, .dataFM],
                canTransmit: true, bandName: "70cm"),
        ],
        hasDualReceiver: false,
        hasATU: true,
        supportsSignalStrength: true,
        requiresVFOSelection: false,
        requiresModeFilter: false,
        supportsSWRMeter: true,
        supportsALCMeter: true,
        supportedVFOOperations: [.toggle],  // ft8x7_vfo_op: RIG_OP_TOGGLE only
        supportedFunctions: [.dcsSquelch, .ctcssSquelch, .ctcssTone, .lock]  // write-only, Hamlib set_func
    )

    /// Yaesu FT-897D - HF/VHF/UHF 100W base/mobile transceiver
    public static let ft897D = RigCapabilities(
        hasVFOB: true,
        hasSplit: true,
        powerControl: true,
        maxPower: 100,  // 100W HF/6m/2m, 50W 70cm
        supportedModes: [.lsb, .usb, .cw, .rtty, .am, .fm, .fmN, .dataUSB, .dataLSB],
        frequencyRange: FrequencyRange(min: 100_000, max: 470_000_000),
        detailedFrequencyRanges: [
            // Same as FT-857D but with built-in ATU
            DetailedFrequencyRange(min: 100_000, max: 1_799_999, modes: [.lsb, .usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 1_800_000, max: 2_000_000, modes: [.lsb, .cw, .rtty, .dataLSB], canTransmit: true, bandName: "160m"),
            DetailedFrequencyRange(min: 2_000_001, max: 3_499_999, modes: [.lsb, .usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 3_500_000, max: 4_000_000, modes: [.lsb, .cw, .rtty, .dataLSB], canTransmit: true, bandName: "80m"),
            DetailedFrequencyRange(min: 4_000_001, max: 6_999_999, modes: [.lsb, .usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 7_000_000, max: 7_300_000, modes: [.lsb, .cw, .rtty, .dataLSB], canTransmit: true, bandName: "40m"),
            DetailedFrequencyRange(min: 7_300_001, max: 10_099_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 10_100_000, max: 10_150_000, modes: [.cw, .usb, .dataUSB], canTransmit: true, bandName: "30m"),
            DetailedFrequencyRange(min: 10_150_001, max: 13_999_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 14_000_000, max: 14_350_000, modes: [.usb, .cw, .rtty, .dataUSB], canTransmit: true, bandName: "20m"),
            DetailedFrequencyRange(min: 14_350_001, max: 18_067_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 18_068_000, max: 18_168_000, modes: [.usb, .cw, .rtty, .dataUSB], canTransmit: true, bandName: "17m"),
            DetailedFrequencyRange(min: 18_168_001, max: 20_999_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 21_000_000, max: 21_450_000, modes: [.usb, .cw, .rtty, .dataUSB], canTransmit: true, bandName: "15m"),
            DetailedFrequencyRange(min: 21_450_001, max: 24_889_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 24_890_000, max: 24_990_000, modes: [.usb, .cw, .rtty, .dataUSB], canTransmit: true, bandName: "12m"),
            DetailedFrequencyRange(min: 24_990_001, max: 27_999_999, modes: [.usb, .cw, .am], canTransmit: false),
            DetailedFrequencyRange(min: 28_000_000, max: 29_700_000, modes: [.usb, .cw, .rtty, .am, .fm, .dataUSB], canTransmit: true, bandName: "10m"),
            DetailedFrequencyRange(min: 29_700_001, max: 49_999_999, modes: [.usb, .fm, .am], canTransmit: false),
            DetailedFrequencyRange(min: 50_000_000, max: 54_000_000, modes: [.usb, .cw, .fm, .dataUSB], canTransmit: true, bandName: "6m"),
            DetailedFrequencyRange(min: 54_000_001, max: 143_999_999, modes: [.usb, .fm, .am], canTransmit: false),
            DetailedFrequencyRange(min: 144_000_000, max: 148_000_000, modes: [.usb, .cw, .fm, .fmN, .dataUSB], canTransmit: true, bandName: "2m"),
            DetailedFrequencyRange(min: 148_000_001, max: 429_999_999, modes: [.fm, .am], canTransmit: false),
            DetailedFrequencyRange(min: 430_000_000, max: 450_000_000, modes: [.usb, .fm, .fmN, .dataUSB], canTransmit: true, bandName: "70cm"),
            DetailedFrequencyRange(min: 450_000_001, max: 470_000_000, modes: [.fm, .am], canTransmit: false),
        ],
        hasDualReceiver: false,
        hasATU: true,  // FT-897D has built-in ATU
        supportsSignalStrength: true,
        supportsCTCSS: true,
        supportsDCS: true,
        supportsDuplex: true,
        availableTuningSteps: [1, 5, 10, 100, 500, 1000, 5000, 6250, 10000, 12500, 20000, 25000, 50000, 100000],
        supportsSWRMeter: true,
        supportsALCMeter: true,
        supportedVFOOperations: [.toggle],  // ft8x7_vfo_op: RIG_OP_TOGGLE only
        supportedFunctions: [.dcsSquelch, .ctcssSquelch, .ctcssTone, .lock]  // write-only, Hamlib set_func
    )

}
