// Generated from Hamlib 49d0aeb3d6c6f2dd78623f973e057869ee8fa374.
// Only exact generic icom_* function registrations are enabled. Special
// model overrides need a separate audit. Original ID-52 commands and lists
// are independently verified in Icom's CI-V and Advanced manuals.
struct IcomReceiverSettingsProfile: Sendable {
    let read: Set<ReceiverSetting>
    let write: Set<ReceiverSetting>
    let offsetBytes: Int
    let steps: [Int: UInt8]
    let tones: Set<Int>
    let codes: Set<Int>

    private static let steps0: [Int: UInt8] = [5000:0,10000:1,12500:2,20000:3,25000:4,50000:5,100000:6,6250:7]
    private static let tones0: Set<Int> = [670,693,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1598,1622,1655,1679,1713,1738,1773,1799,1835,1862,1899,1928,1966,1995,2035,2065,2107,2181,2257,2291,2336,2418,2503,2541]
    private static let codes0: Set<Int> = [17,23,25,26,31,32,36,43,47,50,51,53,54,65,71,72,73,74,114,115,116,122,125,131,132,134,143,145,152,155,156,162,165,172,174,205,212,223,225,226,243,244,245,246,251,252,255,261,263,265,266,271,274,306,311,315,325,331,332,343,346,351,356,364,365,371,411,412,413,423,431,432,445,446,452,454,455,462,464,465,466,503,506,516,523,526,532,546,565,606,612,624,627,631,632,654,662,664,703,712,723,731,732,734,743,754]
    private static let steps1: [Int: UInt8] = [:]
    private static let steps2: [Int: UInt8] = [10:0,100:1,1000:2,5000:3,9000:4,10000:5,12500:6,20000:7,25000:8,100000:9,1000000:16]
    private static let codes1: Set<Int> = [23,25,26,31,32,36,43,47,51,53,54,65,71,72,73,74,114,115,116,122,125,131,132,134,143,145,152,155,156,162,165,172,174,205,212,223,225,226,243,244,245,246,251,252,255,261,263,265,266,271,274,306,311,315,325,331,332,343,346,351,356,364,365,371,411,412,413,423,431,432,445,446,452,454,455,462,464,465,466,503,506,516,523,526,532,546,565,606,612,624,627,631,632,654,662,664,703,712,723,731,732,734,743,754]
    private static let steps3: [Int: UInt8] = [10:0,100:1,1000:2,5000:3,9000:4,10000:5,12500:6,20000:7,25000:8,100000:9]
    private static let codes2: Set<Int> = []
    private static let steps4: [Int: UInt8] = [10:0,100:1,500:2,1000:3,5000:4,6250:5,8330:6,9000:7,10000:8,12500:9,20000:16,25000:17,50000:18,100000:19]
    private static let tones1: Set<Int> = [600,670,693,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1200,1230,1273,1318,1365,1413,1462,1514,1567,1598,1622,1655,1679,1713,1738,1773,1799,1835,1862,1899,1928,1966,1995,2035,2065,2107,2181,2257,2291,2336,2418,2503,2541]
    private static let tones2: Set<Int> = []
    private static let steps5: [Int: UInt8] = [10:0,100:1,1000:2,5000:3,6250:4,9000:5,10000:6,12500:7,20000:8,25000:9,50000:10,100000:11,1000000:12]
    private static let steps6: [Int: UInt8] = [10:0,1000:1,5000:1,9000:1,10000:4,100000:5]
    private static let steps7: [Int: UInt8] = [10:0,100:1,1000:2,5000:3,9000:4,10000:5]
    private static let steps8: [Int: UInt8] = [1:0,100:1,1000:2,5000:3,9000:4,10000:5,12500:6,20000:7,25000:8]
    private static let steps9: [Int: UInt8] = [10:0,100:1,1000:2,5000:3,9000:4,10000:5,12500:6,20000:7,25000:8]
    private static let steps10: [Int: UInt8] = [10:0,1000:1,5000:2,9000:3,10000:4]
    private static let steps11: [Int: UInt8] = [1:0,10:1,50:2,100:3,1000:4,5000:5,6250:6,10000:7,12500:8,20000:9,25000:16,100000:17]
    private static let steps12: [Int: UInt8] = [10:0,100:1,500:2,1000:3,5000:4,6250:5,10000:6,12500:7,20000:8,25000:9,50000:16,100000:17]
    private static let steps13: [Int: UInt8] = [10:0,50:1,100:2,1000:3,2500:4,5000:5,9000:6,10000:7,12500:8,20000:9,25000:16,100000:17,1000000:18]
    private static let steps14: [Int: UInt8] = [100:0,1000:1,5000:2,10000:3,12500:4,20000:5,25000:6,100000:7]
    private static let steps15: [Int: UInt8] = [10:0,100:1,1000:2,5000:3,6250:4,9000:5,10000:6,12500:7,20000:8,25000:9,100000:16,1000000:17]
    private static let steps16: [Int: UInt8] = [10:0,100:1,1000:2,2500:3,3125:4,5000:5,6250:6,8330:7,9000:8,10000:9,12500:16,20000:17,25000:18,100000:19]
    private static let steps17: [Int: UInt8] = [1:0,10:1,100:2,1000:3,2500:4,5000:5,6250:6,9000:7,10000:8,12500:9,20000:16,25000:17,100000:18,1000000:19]

    // IC-2730/7100/9100 register the DCS-code functions as DCS SQL hooks.
    static let models: [IcomRadioModel: Self] = [
        // Original ID-52 CI-V reference, p.4/6: duplex 0F and 3-byte offset.
        .id52: .init(read: [.repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch], write: [.repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch], offsetBytes: 3, steps: [:], tones: tones0, codes: codes1),
        .id1: .init(read: [.repeaterOffset], write: [.tuningStep, .repeaterShift, .repeaterOffset], offsetBytes: 3, steps: steps0, tones: tones0, codes: codes0),
        .ic2730: .init(read: [.repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsSquelch], write: [.repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsSquelch], offsetBytes: 3, steps: steps1, tones: tones0, codes: codes0),
        .ic7000: .init(read: [.repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode], offsetBytes: 3, steps: steps2, tones: tones0, codes: codes1),
        .ic703: .init(read: [.repeaterOffset], write: [.tuningStep, .repeaterShift, .repeaterOffset], offsetBytes: 3, steps: steps3, tones: tones0, codes: codes2),
        .ic705: .init(read: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps4, tones: tones1, codes: codes2),
        .ic706: .init(read: [], write: [.tuningStep, .repeaterShift], offsetBytes: 3, steps: steps3, tones: tones2, codes: codes2),
        .ic706mkii: .init(read: [], write: [.tuningStep, .repeaterShift], offsetBytes: 3, steps: steps3, tones: tones2, codes: codes2),
        .ic706mkiig: .init(read: [.repeaterOffset], write: [.tuningStep, .repeaterShift, .repeaterOffset], offsetBytes: 3, steps: steps3, tones: tones0, codes: codes2),
        .ic7100: .init(read: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsSquelch], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsSquelch], offsetBytes: 3, steps: steps5, tones: tones0, codes: codes1),
        .ic718: .init(read: [], write: [.tuningStep], offsetBytes: 3, steps: steps6, tones: tones2, codes: codes2),
        .ic7200: .init(read: [], write: [.tuningStep], offsetBytes: 3, steps: steps7, tones: tones2, codes: codes2),
        .ic7300: .init(read: [.tuningStep, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps8, tones: tones1, codes: codes2),
        .ic7300mk2: .init(read: [.tuningStep, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps8, tones: tones1, codes: codes2),
        .ic7400: .init(read: [.repeaterOffset, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps9, tones: tones0, codes: codes0),
        .ic7410: .init(read: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps9, tones: tones0, codes: codes2),
        .ic746: .init(read: [.tuningStep, .repeaterShift, .repeaterOffset], write: [.tuningStep, .repeaterShift, .repeaterOffset], offsetBytes: 3, steps: steps9, tones: tones0, codes: codes2),
        .ic746pro: .init(read: [.repeaterOffset, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps9, tones: tones0, codes: codes0),
        .ic756: .init(read: [.tuningStep], write: [.tuningStep], offsetBytes: 3, steps: steps10, tones: tones0, codes: codes2),
        .ic756pro: .init(read: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps9, tones: tones0, codes: codes2),
        .ic756proII: .init(read: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps9, tones: tones0, codes: codes2),
        .ic756proIII: .init(read: [.tuningStep, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps9, tones: tones0, codes: codes2),
        .ic7600: .init(read: [.tuningStep, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps9, tones: tones0, codes: codes2),
        .ic7610: .init(read: [.tuningStep, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps9, tones: tones0, codes: codes2),
        .ic7700: .init(read: [.tuningStep, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps9, tones: tones0, codes: codes2),
        .ic7760: .init(read: [.tuningStep, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps9, tones: tones0, codes: codes2),
        .ic7800: .init(read: [.tuningStep, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps9, tones: tones0, codes: codes2),
        .ic7850: .init(read: [.tuningStep, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps9, tones: tones0, codes: codes2),
        .ic7851: .init(read: [.tuningStep, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps9, tones: tones0, codes: codes2),
        .ic905: .init(read: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps4, tones: tones1, codes: codes2),
        .ic9100: .init(read: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsSquelch], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsSquelch], offsetBytes: 3, steps: steps11, tones: tones0, codes: codes1),
        .ic910h: .init(read: [.tuningStep, .repeaterOffset, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps11, tones: tones0, codes: codes2),
        .ic9700: .init(read: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch], offsetBytes: 3, steps: steps12, tones: tones1, codes: codes2),
        .icf8101: .init(read: [], write: [], offsetBytes: 3, steps: steps1, tones: tones2, codes: codes2),
        .icr30: .init(read: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssSquelch, .dcsSquelch], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssSquelch, .dcsSquelch], offsetBytes: 4, steps: steps13, tones: tones0, codes: codes1),
        .icr6: .init(read: [.ctcssSquelch, .dcsSquelch], write: [.ctcssSquelch, .dcsSquelch], offsetBytes: 3, steps: steps13, tones: tones0, codes: codes1),
        .icr7100: .init(read: [.tuningStep], write: [.tuningStep], offsetBytes: 3, steps: steps14, tones: tones2, codes: codes2),
        .icr75: .init(read: [], write: [.tuningStep], offsetBytes: 3, steps: steps15, tones: tones2, codes: codes2),
        .icr8600: .init(read: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssSquelch, .dcsSquelch], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssSquelch, .dcsSquelch], offsetBytes: 4, steps: steps16, tones: tones0, codes: codes1),
        .icr9500: .init(read: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssSquelch, .dcsSquelch], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssSquelch, .dcsSquelch], offsetBytes: 3, steps: steps17, tones: tones0, codes: codes1),
        .id31: .init(read: [.repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch], write: [.repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch], offsetBytes: 3, steps: steps1, tones: tones0, codes: codes0),
        .id4100: .init(read: [.repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch], write: [.repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch], offsetBytes: 3, steps: steps1, tones: tones0, codes: codes0),
        .id51: .init(read: [.repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch], write: [.repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch], offsetBytes: 3, steps: steps1, tones: tones0, codes: codes0),
        .id5100: .init(read: [.repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch], write: [.repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch], offsetBytes: 3, steps: steps1, tones: tones0, codes: codes0),
        .id52Plus: .init(read: [.repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch], write: [.repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode, .dcsSquelch], offsetBytes: 3, steps: steps1, tones: tones0, codes: codes0),
        .xieguG90: .init(read: [.repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode], offsetBytes: 3, steps: steps7, tones: tones0, codes: codes1),
        .xieguX6100: .init(read: [.repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode], offsetBytes: 3, steps: steps7, tones: tones0, codes: codes1),
        .xieguX6200: .init(read: [.repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode], write: [.tuningStep, .repeaterShift, .repeaterOffset, .ctcssTone, .ctcssSquelch, .dcsCode], offsetBytes: 3, steps: steps7, tones: tones0, codes: codes1),
    ]
}
