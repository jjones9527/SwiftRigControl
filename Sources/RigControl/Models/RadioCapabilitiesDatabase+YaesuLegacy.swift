import Foundation

extension RadioCapabilitiesDatabase.Yaesu {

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

  /// Yaesu FT-2000 - HF/6m 100W transceiver
  public static let ft2000 = RigCapabilities(
    hasVFOB: true,
    hasSplit: true,
    powerControl: true,
    maxPower: 100,  // 200W in FT-2000D model
    supportedModes: [.lsb, .usb, .cw, .cwR, .rtty, .rttyR, .am, .fm, .dataUSB, .dataLSB, .dataFM],
    frequencyRange: FrequencyRange(min: 30_000, max: 60_000_000),
    detailedFrequencyRanges: [
      // General coverage receive
      DetailedFrequencyRange(
        min: 30_000, max: 1_799_999, modes: [.lsb, .usb, .cw, .am], canTransmit: false),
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
        min: 54_000_001, max: 60_000_000, modes: [.usb, .am], canTransmit: false),
    ],
    hasDualReceiver: true,
    hasATU: false,
    supportsSignalStrength: true,
    requiresVFOSelection: false,
    requiresModeFilter: true,
    supportsRFPowerMeter: true,
    supportsSWRMeter: true,
    supportsALCMeter: true,
    supportsCompMeter: true,
    supportsVoltageMeter: true,
    supportsCurrentMeter: true,
    supportsCWKeyer: true,
    supportsSendCW: true,
        supportsVFOScan: true,  // Hamlib scan_ops = RIG_SCAN_VFO
    antennaCount: 2,
    supportedVFOOperations: [.bandDown, .bandUp, .copyVFO, .exchange, .memoryToVFO, .stepDown, .stepUp, .toggle, .tune, .vfoToMemory],
    supportedFunctions: [.audioPeakFilter, .autoNotch, .compressor, .ctcssSquelch, .ctcssTone, .lock, .manualNotch, .monitor, .noiseBlanker2, .tuner, .vox],
    preampLevels: [10, 17]
  )

  /// Shared FT-1000MP-family capabilities. The CAT surface is identical;
  /// rated transmitter output is the only capability difference.
  private static func ft1000MPCapabilities(maxPower: Int) -> RigCapabilities {
    RigCapabilities(
      hasVFOB: true,
      hasSplit: true,
      powerControl: false,
      maxPower: maxPower,
      supportedModes: [.lsb, .usb, .cw, .cwR, .rtty, .rttyR, .am, .fm],
      frequencyRange: FrequencyRange(min: 100_000, max: 30_000_000),
      detailedFrequencyRanges: [
        DetailedFrequencyRange(
          min: 100_000, max: 1_799_999, modes: [.lsb, .usb, .cw, .cwR, .am], canTransmit: false),
        DetailedFrequencyRange(
          min: 1_800_000, max: 2_000_000, modes: [.lsb, .cw, .cwR, .rtty, .rttyR],
          canTransmit: true, bandName: "160m"),
        DetailedFrequencyRange(
          min: 2_000_001, max: 3_499_999, modes: [.lsb, .usb, .cw, .cwR, .am], canTransmit: false),
        DetailedFrequencyRange(
          min: 3_500_000, max: 4_000_000, modes: [.lsb, .cw, .cwR, .rtty, .rttyR],
          canTransmit: true, bandName: "80m"),
        DetailedFrequencyRange(
          min: 4_000_001, max: 6_999_999, modes: [.lsb, .usb, .cw, .cwR, .am], canTransmit: false),
        DetailedFrequencyRange(
          min: 7_000_000, max: 7_300_000, modes: [.lsb, .cw, .cwR, .rtty, .rttyR],
          canTransmit: true, bandName: "40m"),
        DetailedFrequencyRange(
          min: 7_300_001, max: 10_099_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
        DetailedFrequencyRange(
          min: 10_100_000, max: 10_150_000, modes: [.cw, .cwR, .usb], canTransmit: true,
          bandName: "30m"),
        DetailedFrequencyRange(
          min: 10_150_001, max: 13_999_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
        DetailedFrequencyRange(
          min: 14_000_000, max: 14_350_000, modes: [.usb, .cw, .cwR, .rtty, .rttyR],
          canTransmit: true, bandName: "20m"),
        DetailedFrequencyRange(
          min: 14_350_001, max: 18_067_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
        DetailedFrequencyRange(
          min: 18_068_000, max: 18_168_000, modes: [.usb, .cw, .cwR, .rtty, .rttyR],
          canTransmit: true, bandName: "17m"),
        DetailedFrequencyRange(
          min: 18_168_001, max: 20_999_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
        DetailedFrequencyRange(
          min: 21_000_000, max: 21_450_000, modes: [.usb, .cw, .cwR, .rtty, .rttyR],
          canTransmit: true, bandName: "15m"),
        DetailedFrequencyRange(
          min: 21_450_001, max: 24_889_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
        DetailedFrequencyRange(
          min: 24_890_000, max: 24_990_000, modes: [.usb, .cw, .cwR, .rtty, .rttyR],
          canTransmit: true, bandName: "12m"),
        DetailedFrequencyRange(
          min: 24_990_001, max: 27_999_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
        DetailedFrequencyRange(
          min: 28_000_000, max: 29_700_000, modes: [.usb, .cw, .cwR, .rtty, .rttyR, .fm],
          canTransmit: true, bandName: "10m"),
        DetailedFrequencyRange(
          min: 29_700_001, max: 30_000_000, modes: [.usb, .am], canTransmit: false),
      ],
      hasDualReceiver: true,
      hasATU: true,
      supportsSignalStrength: true,
      requiresVFOSelection: false,
      requiresModeFilter: false,
      supportsRFPowerMeter: true,
      supportsSWRMeter: true,
      supportsALCMeter: true,
      supportsCompMeter: true
    )
  }

  /// Yaesu FT-1000MP — original 100 W HF flagship (1995).
  public static let ft1000MP = ft1000MPCapabilities(maxPower: 100)

  /// Yaesu FT-1000MP MARK-V — 200 W desktop variant (2000).
  public static let ft1000MPMkV = ft1000MPCapabilities(maxPower: 200)

  /// Yaesu FT-1000MP MARK-V Field — 100 W field variant (2001).
  public static let ft1000MPMkVField = ft1000MPCapabilities(maxPower: 100)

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

  /// Yaesu FT-450 - HF/6m 100W transceiver with optional ATU
  ///
  /// Non-D version (predecessor to FT-450D). Basic CAT support, 38400 baud.
  public static let ft450 = RigCapabilities(
    hasVFOB: true,
    hasSplit: true,
    powerControl: true,
    maxPower: 100,
    supportedModes: [.lsb, .usb, .cw, .cwR, .rtty, .rttyR, .am, .fm, .dataUSB, .dataLSB],
    frequencyRange: FrequencyRange(min: 100_000, max: 56_000_000),
    detailedFrequencyRanges: [
      DetailedFrequencyRange(
        min: 100_000, max: 1_799_999, modes: [.lsb, .usb, .cw, .cwR, .am], canTransmit: false),
      DetailedFrequencyRange(
        min: 1_800_000, max: 2_000_000, modes: [.lsb, .cw, .cwR, .rtty, .rttyR, .dataLSB],
        canTransmit: true, bandName: "160m"),
      DetailedFrequencyRange(
        min: 2_000_001, max: 3_499_999, modes: [.lsb, .usb, .cw, .cwR, .am], canTransmit: false),
      DetailedFrequencyRange(
        min: 3_500_000, max: 4_000_000, modes: [.lsb, .cw, .cwR, .rtty, .rttyR, .dataLSB],
        canTransmit: true, bandName: "80m"),
      DetailedFrequencyRange(
        min: 4_000_001, max: 6_999_999, modes: [.lsb, .usb, .cw, .cwR, .am], canTransmit: false),
      DetailedFrequencyRange(
        min: 7_000_000, max: 7_300_000, modes: [.lsb, .cw, .cwR, .rtty, .rttyR, .dataLSB],
        canTransmit: true, bandName: "40m"),
      DetailedFrequencyRange(
        min: 7_300_001, max: 10_099_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
      DetailedFrequencyRange(
        min: 10_100_000, max: 10_150_000, modes: [.cw, .cwR, .usb, .dataUSB], canTransmit: true,
        bandName: "30m"),
      DetailedFrequencyRange(
        min: 10_150_001, max: 13_999_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
      DetailedFrequencyRange(
        min: 14_000_000, max: 14_350_000, modes: [.usb, .cw, .cwR, .rtty, .rttyR, .dataUSB],
        canTransmit: true, bandName: "20m"),
      DetailedFrequencyRange(
        min: 14_350_001, max: 18_067_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
      DetailedFrequencyRange(
        min: 18_068_000, max: 18_168_000, modes: [.usb, .cw, .cwR, .rtty, .rttyR, .dataUSB],
        canTransmit: true, bandName: "17m"),
      DetailedFrequencyRange(
        min: 18_168_001, max: 20_999_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
      DetailedFrequencyRange(
        min: 21_000_000, max: 21_450_000, modes: [.usb, .cw, .cwR, .rtty, .rttyR, .dataUSB],
        canTransmit: true, bandName: "15m"),
      DetailedFrequencyRange(
        min: 21_450_001, max: 24_889_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
      DetailedFrequencyRange(
        min: 24_890_000, max: 24_990_000, modes: [.usb, .cw, .cwR, .rtty, .rttyR, .dataUSB],
        canTransmit: true, bandName: "12m"),
      DetailedFrequencyRange(
        min: 24_990_001, max: 27_999_999, modes: [.usb, .cw, .cwR, .am], canTransmit: false),
      DetailedFrequencyRange(
        min: 28_000_000, max: 29_700_000, modes: [.usb, .cw, .cwR, .am, .fm, .dataUSB],
        canTransmit: true, bandName: "10m"),
      DetailedFrequencyRange(
        min: 29_700_001, max: 49_999_999, modes: [.usb, .fm, .am], canTransmit: false),
      DetailedFrequencyRange(
        min: 50_000_000, max: 54_000_000, modes: [.usb, .cw, .cwR, .fm, .dataUSB],
        canTransmit: true, bandName: "6m"),
      DetailedFrequencyRange(
        min: 54_000_001, max: 56_000_000, modes: [.usb, .am], canTransmit: false),
    ],
    hasDualReceiver: false,
    hasATU: true,
    supportsSignalStrength: true,
    requiresVFOSelection: false,
    requiresModeFilter: false,
    supportsRFPowerMeter: true,
    supportsSWRMeter: true,
    supportsALCMeter: true,
    supportsCWKeyer: true,
    supportsSendCW: true,
        supportsVFOScan: true,  // Hamlib scan_ops = RIG_SCAN_VFO
    supportedVFOOperations: [.bandDown, .bandUp, .copyVFO, .exchange, .stepDown, .stepUp, .toggle, .tune],
    supportedFunctions: [.ctcssSquelch, .ctcssTone, .lock, .manualNotch, .monitor, .tuner, .vox],
    preampLevels: [10]
  )

  /// Yaesu FTDX-3000 - HF/6m 100W transceiver
  public static let ftdx3000 = RigCapabilities(
    hasVFOB: true,
    hasSplit: true,
    powerControl: true,
    maxPower: 100,
    supportedModes: [.lsb, .usb, .cw, .cwR, .rtty, .rttyR, .am, .fm, .dataUSB, .dataLSB, .dataFM],
    frequencyRange: FrequencyRange(min: 30_000, max: 56_000_000),
    detailedFrequencyRanges: [
      // General coverage receive
      DetailedFrequencyRange(
        min: 30_000, max: 1_799_999, modes: [.lsb, .usb, .cw, .am], canTransmit: false),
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
        min: 54_000_001, max: 56_000_000, modes: [.usb, .am], canTransmit: false),
    ],
    hasDualReceiver: false,
    hasATU: false,
    supportsSignalStrength: true,
    requiresVFOSelection: false,
    requiresModeFilter: true,
    supportsRFPowerMeter: true,
    supportsSWRMeter: true,
    supportsALCMeter: true,
    supportsCompMeter: true,
    supportsVoltageMeter: true,
    supportsCurrentMeter: true,
    supportsCWKeyer: true,
    supportsSendCW: true,
        supportsVFOScan: true,  // Hamlib scan_ops = RIG_SCAN_VFO
    antennaCount: 3,
    supportedVFOOperations: [.bandDown, .bandUp, .copyVFO, .exchange, .memoryToVFO, .stepDown, .stepUp, .toggle, .tune, .vfoToMemory],
    supportedFunctions: [.audioPeakFilter, .autoNotch, .compressor, .ctcssSquelch, .ctcssTone, .lock, .manualNotch, .monitor, .noiseBlanker2, .tuner, .vox],
    preampLevels: [10, 17]
  )

}
