// Hamlib 49d0aeb kenwood.c:5250-5560 and per-model private caps.
/// Model identity for verified Kenwood-compatible CTCSS value commands.
public enum KenwoodReceiverSettingsModel: String, Sendable, CaseIterable {
    /// TS-2000 tone table and command profile.
    case ts2000 = "TS-2000"
    /// TS-570D tone table and command profile.
    case ts570d = "TS-570D"
    /// TS-570S tone table and command profile.
    case ts570s = "TS-570S"
    /// TS-590S tone table and command profile.
    case ts590s = "TS-590S"
    /// TS-590SG tone table and command profile.
    case ts590sg = "TS-590SG"
    /// TS-850S tone table and command profile.
    case ts850s = "TS-850S"
    /// TS-870S tone table and command profile.
    case ts870s = "TS-870S"
    /// TS-890S tone table and command profile.
    case ts890s = "TS-890S"
    /// TS-950S tone table and command profile.
    case ts950s = "TS-950S"
    /// TS-950SDX tone table and command profile.
    case ts950sdx = "TS-950SDX"
    /// TS-990S tone table and command profile.
    case ts990s = "TS-990S"
    /// PiHPSDR tone table and command profile.
    case pihpsdr = "PiHPSDR"
    /// TX-500 tone table and command profile.
    case tx500 = "TX-500"
}

struct KenwoodReceiverSettingsProfile: Sendable {
    let toneWriteStyle: Int
    let squelch: Bool
    let base: Int
    let tones: [Int]
    static let models: [KenwoodReceiverSettingsModel: Self] = [
        .ts2000: .init(toneWriteStyle: 2, squelch: true, base: 1, tones: [670,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1622,1679,1738,1799,1862,1928,2035,2107,2181,2257,2336,2418,2503,17500]),
        .ts570d: .init(toneWriteStyle: 1, squelch: false, base: 1, tones: [670,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1622,1679,1738,1799,1862,1928,2035,2107,2181,2257,2336,2418,2503]),
        .ts570s: .init(toneWriteStyle: 1, squelch: false, base: 1, tones: [670,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1622,1679,1738,1799,1862,1928,2035,2107,2181,2257,2336,2418,2503]),
        .ts590s: .init(toneWriteStyle: 1, squelch: false, base: 0, tones: [670,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1622,1679,1738,1799,1862,1928,2035,2107,2181,2257,2336,2418,2503]),
        .ts590sg: .init(toneWriteStyle: 1, squelch: false, base: 0, tones: [670,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1622,1679,1738,1799,1862,1928,2035,2107,2181,2257,2336,2418,2503]),
        .ts850s: .init(toneWriteStyle: 2, squelch: false, base: 1, tones: [670,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1622,1679,1738,1799,1862,1928,2035,2107,2181,2257,2336,2418,2503]),
        .ts870s: .init(toneWriteStyle: 1, squelch: false, base: 1, tones: [670,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1622,1679,1738,1799,1862,1928,2035,2107,2181,2257,2336,2418,2503]),
        .ts890s: .init(toneWriteStyle: 2, squelch: true, base: 0, tones: [670,693,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1598,1622,1655,1679,1713,1738,1773,1799,1835,1862,1899,1928,1966,1995,2035,2065,2107,2181,2257,2291,2336,2418,2503,2541,17500]),
        .ts950s: .init(toneWriteStyle: 1, squelch: false, base: 1, tones: [670,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1622,1679,1738,1799,1862,1928,2035,2107,2181,2257,2336,2418,2503]),
        .ts950sdx: .init(toneWriteStyle: 1, squelch: false, base: 1, tones: [670,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1622,1679,1738,1799,1862,1928,2035,2107,2181,2257,2336,2418,2503]),
        .ts990s: .init(toneWriteStyle: 2, squelch: true, base: 0, tones: [670,693,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1622,1679,1738,1799,1862,1928,2035,2065,2107,2181,2257,2291,2336,2418,2503,2541]),
        .pihpsdr: .init(toneWriteStyle: 2, squelch: true, base: 1, tones: [670,693,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1598,1622,1655,1679,1713,1738,1773,1799,1835,1862,1899,1928,1966,1995,2035,2065,2107,2181,2257,2291,2336,2418,2503,2541]),
        .tx500: .init(toneWriteStyle: 2, squelch: true, base: 1, tones: [670,719,744,770,797,825,854,885,915,948,974,1000,1035,1072,1109,1148,1188,1230,1273,1318,1365,1413,1462,1514,1567,1622,1679,1738,1799,1862,1928,2035,2107,2181,2257,2336,2418,2503,17500]),
    ]
}
