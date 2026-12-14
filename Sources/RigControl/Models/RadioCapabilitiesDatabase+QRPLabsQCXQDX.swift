import Foundation

// QRP Labs QCX/QDX capabilities, from Hamlib `qrplabs_caps`
// (model 2052, `rigs/kenwood/ts480.c:1482-1681` @c615128f2).
//
// Hamlib's caps are the TS-480's, minus power on/off, antenna, scan and
// voice memory, plus a clock. Everything below is what those caps declare,
// not what the kit radios are known to do: this is a definition-only radio.
//
// - Receive 100 kHz to 59.999999 MHz (`ts480.c:1541-1544`); transmit on the
//   region 2 amateur bands, 160 m to 6 m including 60 m (`ts480.c:1545-1568`).
// - Modes: the TS-480 set (AM, CW, CW-R, LSB, USB, FM, RTTY, RTTY-R), plus
//   DATA-LSB / DATA-USB, which Hamlib's emulation remap sends as `MD6` /
//   `MD9` (see `KenwoodLevelProfile.usesQRPLabsModeTable`). Hamlib's TX
//   range lists only CW, SSB, FM, RTTY and AM; every mode is listed as
//   transmittable here, because the DATA modes ride on `MD6` / `MD9`.
// - Preamp 12 dB, attenuator 12 dB, AGC off / fast / slow, RIT and XIT
//   ±9.99 kHz (`ts480.c:1504-1512`).
// - Levels `TS480_LEVEL_GET` / `TS480_LEVEL_SET` (`ts480.c:43-55`), which
//   include the S-meter and the RF power, SWR, ALC and compression meters.
// - Functions `TS480_FUNC_ALL` (`ts480.c:57-58`): NB, COMP, VOX, NR, BC,
//   BC2, RIT, XIT, TUNER, MON, FBKIN, LOCK. NB, NR, RIT, XIT and full
//   break-in have their own traits, so the set below holds the rest.
// - VFO operations `TS480_VFO_OPS` (`ts480.c:60`).
// - `send_morse` (KY) and `KEYSPD`, so CW keyer and CW text are declared.
//
// Not declared by Hamlib, so left false here (the shared code throws
// `RigError.unsupportedOperation`): remote power on/off, antenna
// selection, scanning, CTCSS / DCS, voice memory, a second receiver.
//
// Power: Hamlib's TX ranges carry the TS-480's 5-100 W (copied), but its
// `RFPOWER` write reads the radio's own `PC` limits at run time
// (`kenwood.c:3721-3877`). `maxPower` only clamps the `PC` watts we send;
// 5 W is the kits' QRP class.

extension RadioCapabilitiesDatabase.QRPLabs {
    /// QRP Labs QCX / QDX family (Hamlib model 2052, "QCX/QDX").
    ///
    /// A TS-480-compatible CAT subset, as Hamlib declares it. Definition-only:
    /// not verified on hardware.
    public static let qcxQDX = RigCapabilities(
        hasVFOB: true,
        hasSplit: true,
        powerControl: true,
        maxPower: 5,
        supportedModes: qcxQDXModes,
        frequencyRange: FrequencyRange(min: 100_000, max: 59_999_999),
        detailedFrequencyRanges: qcxQDXRanges,
        hasDualReceiver: false,
        hasATU: true,
        supportsSignalStrength: true,
        supportsRIT: true,
        supportsXIT: true,
        supportsRFPowerMeter: true,
        supportsSWRMeter: true,
        supportsALCMeter: true,
        supportsCompMeter: true,
        supportsCWKeyer: true,
        supportsSendCW: true,
        antennaCount: 1,
        supportedVFOOperations: .kenwoodStandard,
        supportedFunctions: [.compressor, .vox, .beatCancel, .beatCancel2, .tuner, .monitor, .lock],
        preampLevels: [12]
    )

    private static let qcxQDXModes: Set<Mode> = [
        .lsb, .usb, .cw, .cwR, .am, .fm, .rtty, .rttyR, .dataLSB, .dataUSB,
    ]

    /// Region 2 transmit bands (`ts480.c:1545-1568`) with the receive-only
    /// gaps between them, across the 100 kHz-59.999999 MHz receive range.
    private static let qcxQDXRanges: [DetailedFrequencyRange] = {
        let bands: [(min: UInt64, max: UInt64, name: String)] = [
            (1_800_000, 1_999_999, "160m"), (3_500_000, 3_999_999, "80m"),
            (5_250_000, 5_450_000, "60m"), (7_000_000, 7_300_000, "40m"),
            (10_100_000, 10_150_000, "30m"), (14_000_000, 14_350_000, "20m"),
            (18_068_000, 18_168_000, "17m"), (21_000_000, 21_450_000, "15m"),
            (24_890_000, 24_990_000, "12m"), (28_000_000, 29_700_000, "10m"),
            (50_000_000, 52_000_000, "6m"),
        ]
        var ranges: [DetailedFrequencyRange] = []
        var next: UInt64 = 100_000
        for band in bands {
            ranges.append(DetailedFrequencyRange(min: next, max: band.min - 1,
                                                 modes: qcxQDXModes, canTransmit: false))
            ranges.append(DetailedFrequencyRange(min: band.min, max: band.max,
                                                 modes: qcxQDXModes, canTransmit: true,
                                                 bandName: band.name))
            next = band.max + 1
        }
        ranges.append(DetailedFrequencyRange(min: next, max: 59_999_999,
                                             modes: qcxQDXModes, canTransmit: false))
        return ranges
    }()
}
