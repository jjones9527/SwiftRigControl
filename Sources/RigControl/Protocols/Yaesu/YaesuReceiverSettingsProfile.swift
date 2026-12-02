// Hamlib 49d0aeb: public tuning tables and newcat.c command registrations.
/// Model identity for explicitly mapped Yaesu newcat receiver settings.
/// These profiles are independent of transport and set-command verification quirks.
public enum YaesuReceiverSettingsModel: String, Sendable, CaseIterable {
    /// FT-2000 CAT command and tuning-step profile.
    case ft2000 = "FT-2000"
    /// FT-450 CAT command and tuning-step profile.
    case ft450 = "FT-450"
    /// FT-450D CAT command and tuning-step profile.
    case ft450d = "FT-450D"
    /// FT-710 CAT command and tuning-step profile.
    case ft710 = "FT-710"
    /// FT-891 CAT command and tuning-step profile.
    case ft891 = "FT-891"
    /// FT-950 CAT command and tuning-step profile.
    case ft950 = "FT-950"
    /// FT-991 CAT command and tuning-step profile.
    case ft991 = "FT-991"
    /// FT-991A CAT command and tuning-step profile.
    case ft991a = "FT-991A"
    /// FTDX-10 CAT command and tuning-step profile.
    case ftdx10 = "FTDX-10"
    /// FTDX-101D CAT command and tuning-step profile.
    case ftdx101d = "FTDX-101D"
    /// FTDX-101MP CAT command and tuning-step profile.
    case ftdx101mp = "FTDX-101MP"
    /// FTDX-1200 CAT command and tuning-step profile.
    case ftdx1200 = "FTDX-1200"
    /// FTDX-3000 CAT command and tuning-step profile.
    case ftdx3000 = "FTDX-3000"
    /// FTDX-5000 CAT command and tuning-step profile.
    case ftdx5000 = "FTDX-5000"
    /// FTDX-9000 CAT command and tuning-step profile.
    case ftdx9000 = "FTDX-9000"
    /// FTX-1 CAT command and tuning-step profile.
    case ftx1 = "FTX-1"
}

struct YaesuReceiverSettingsProfile: Sendable {
    let settings: Set<ReceiverSetting>
    let targetableMode: Bool
    let targetableTone: Bool
    let longToneIndex: Bool
    let steps: [Mode: [Int]]
    let tones: [Int]
    let offsetCommands: [String]
    let offsetUnit: Int

    private static let steps0: [Mode: [Int]] = [
        .cw: [10, 100],
        .usb: [10, 100],
        .lsb: [10, 100],
        .rtty: [10, 100],
        .cwR: [10, 100],
        .rttyR: [10, 100],
        .dataLSB: [10, 100],
        .dataUSB: [10, 100],
        .am: [100, 1000],
        .amN: [100, 1000],
        .fm: [100, 1000],
        .dataFM: [100, 1000],
        .fmN: [100, 1000],
    ]
    private static let steps1: [Mode: [Int]] = [
        .cw: [10, 100],
        .usb: [10, 100],
        .lsb: [10, 100],
        .rtty: [10, 100],
        .cwR: [10, 100],
        .rttyR: [10, 100],
        .dataLSB: [10, 100],
        .dataUSB: [10, 100],
        .am: [100, 1000],
        .fm: [100, 1000],
        .dataFM: [100, 1000],
    ]
    private static let steps2: [Mode: [Int]] = [
        .cw: [10, 100],
        .usb: [10, 100],
        .lsb: [10, 100],
        .rtty: [10, 100],
        .cwR: [10, 100],
        .rttyR: [10, 100],
        .dataLSB: [10, 100],
        .dataUSB: [10, 100],
        .am: [100, 1000],
        .amN: [100, 1000],
        .fm: [100, 1000],
        .dataFM: [100, 1000],
        .fmN: [100, 1000],
        .dataFMN: [100, 1000],
    ]
    private static let steps3: [Mode: [Int]] = [
        .cw: [10, 100],
        .usb: [10, 100],
        .lsb: [10, 100],
        .rtty: [10, 100],
        .cwR: [10, 100],
        .rttyR: [10, 100],
        .dataLSB: [10, 100],
        .dataUSB: [10, 100],
        .am: [100, 1000],
        .fm: [100, 1000],
        .fmN: [100, 1000],
    ]
    private static let steps4: [Mode: [Int]] = [
        .cw: [10, 100],
        .usb: [10, 100],
        .lsb: [10, 100],
        .rtty: [10, 100],
        .cwR: [10, 100],
        .rttyR: [10, 100],
        .dataLSB: [10, 100],
        .dataUSB: [10, 100],
        .am: [100, 1000],
        .fm: [100, 1000],
        .dataFM: [100, 1000],
        .fmN: [100, 1000],
    ]
    private static let steps5: [Mode: [Int]] = [
        .cw: [10, 100],
        .usb: [10, 100],
        .lsb: [10, 100],
        .rtty: [10, 100],
        .cwR: [10, 100],
        .rttyR: [10, 100],
        .dataLSB: [10, 100],
        .dataUSB: [10, 100],
        .am: [100, 1000],
        .amN: [100, 1000],
        .fm: [100, 1000],
        .dataFM: [100, 1000],
        .fmN: [100, 1000],
        .c4fm: [100, 1000],
    ]
    private static let tones: [Int] = [670,693,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1598,1622,1655,1679,1713,1738,1773,1799,1835,1862,1899,1928,1966,1995,2035,2065,2107,2181,2257,2291,2336,2418,2503,2541]

    static let models: [YaesuReceiverSettingsModel: Self] = [
        .ft2000: .init(settings: [.tuningStep, .repeaterShift, .ctcssTone, .ctcssSquelch, .repeaterOffset], targetableMode: true, targetableTone: true, longToneIndex: false, steps: steps0, tones: tones, offsetCommands: ["EX076", "EX077", "", ""], offsetUnit: 1000),
        .ft450: .init(settings: [.tuningStep, .repeaterShift, .ctcssTone, .ctcssSquelch, .repeaterOffset], targetableMode: false, targetableTone: false, longToneIndex: false, steps: steps1, tones: tones, offsetCommands: ["EX050", "EX050", "EX050", "EX050"], offsetUnit: 100000),
        .ft450d: .init(settings: [.tuningStep, .repeaterShift, .ctcssTone, .ctcssSquelch, .repeaterOffset], targetableMode: false, targetableTone: false, longToneIndex: false, steps: steps1, tones: tones, offsetCommands: ["EX050", "EX050", "EX050", "EX050"], offsetUnit: 100000),
        .ft710: .init(settings: [.tuningStep, .repeaterShift, .ctcssTone, .ctcssSquelch, .repeaterOffset], targetableMode: true, targetableTone: false, longToneIndex: false, steps: steps2, tones: tones, offsetCommands: ["EX010318", "EX010319", "", ""], offsetUnit: 1000),
        .ft891: .init(settings: [.tuningStep, .repeaterShift, .ctcssTone, .ctcssSquelch, .repeaterOffset], targetableMode: false, targetableTone: false, longToneIndex: true, steps: steps3, tones: tones, offsetCommands: ["EX0904", "EX0905", "", ""], offsetUnit: 1000),
        .ft950: .init(settings: [.tuningStep, .repeaterShift, .ctcssTone, .ctcssSquelch, .repeaterOffset], targetableMode: false, targetableTone: false, longToneIndex: false, steps: steps4, tones: tones, offsetCommands: ["EX057", "EX058", "", ""], offsetUnit: 1000),
        .ft991: .init(settings: [.tuningStep, .repeaterShift, .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch, .repeaterOffset], targetableMode: false, targetableTone: false, longToneIndex: true, steps: steps5, tones: tones, offsetCommands: ["EX080", "EX081", "EX082", "EX083"], offsetUnit: 1000),
        .ft991a: .init(settings: [.tuningStep, .repeaterShift, .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch, .repeaterOffset], targetableMode: false, targetableTone: false, longToneIndex: true, steps: steps5, tones: tones, offsetCommands: ["EX080", "EX081", "EX082", "EX083"], offsetUnit: 1000),
        .ftdx10: .init(settings: [.tuningStep, .repeaterShift, .ctcssTone, .ctcssSquelch, .repeaterOffset], targetableMode: true, targetableTone: true, longToneIndex: true, steps: steps2, tones: tones, offsetCommands: ["EX010317", "EX010318", "", ""], offsetUnit: 1000),
        .ftdx101d: .init(settings: [.tuningStep, .repeaterShift, .ctcssTone, .ctcssSquelch, .repeaterOffset], targetableMode: true, targetableTone: true, longToneIndex: true, steps: steps2, tones: tones, offsetCommands: ["EX010315", "EX010316", "", ""], offsetUnit: 1000),
        .ftdx101mp: .init(settings: [.tuningStep, .repeaterShift, .ctcssTone, .ctcssSquelch, .repeaterOffset], targetableMode: true, targetableTone: true, longToneIndex: true, steps: steps2, tones: tones, offsetCommands: ["EX010315", "EX010316", "", ""], offsetUnit: 1000),
        .ftdx1200: .init(settings: [.tuningStep, .repeaterShift, .ctcssTone, .ctcssSquelch, .repeaterOffset], targetableMode: false, targetableTone: false, longToneIndex: false, steps: steps4, tones: tones, offsetCommands: ["EX087", "EX088", "", ""], offsetUnit: 1000),
        .ftdx3000: .init(settings: [.tuningStep, .repeaterShift, .ctcssTone, .ctcssSquelch, .repeaterOffset], targetableMode: false, targetableTone: false, longToneIndex: false, steps: steps0, tones: tones, offsetCommands: ["EX086", "EX087", "", ""], offsetUnit: 1000),
        .ftdx5000: .init(settings: [.tuningStep, .repeaterShift, .ctcssTone, .ctcssSquelch, .repeaterOffset], targetableMode: true, targetableTone: false, longToneIndex: false, steps: steps0, tones: tones, offsetCommands: ["EX081", "EX082", "", ""], offsetUnit: 1000),
        .ftdx9000: .init(settings: [.tuningStep, .repeaterShift, .ctcssTone, .ctcssSquelch], targetableMode: true, targetableTone: true, longToneIndex: false, steps: steps1, tones: tones, offsetCommands: ["", "", "", ""], offsetUnit: 1000),
    ]
}
