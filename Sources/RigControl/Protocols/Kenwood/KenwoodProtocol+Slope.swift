import Foundation

// MARK: - SLOPE_LOW / SLOPE_HIGH (Hamlib-unit levels)
//
// Ported from Hamlib 49d0aeb kenwood.c kenwood_set_level / kenwood_get_level
// and kenwood_find_slope_filter_for_frequency / _for_value (kenwood.c:3880-3990):
//
// - Models with a slope table (ts2000.c:189-236 for the TS-2000 and
//   SDR-Console, ts480.c:1163-1215, ts590.c:1675-1719) convert Hz to the
//   `SL`/`SH` index of the first entry for the current mode whose cut-off
//   is at or above the request, else the last entry for that mode.
// - When the mode has no entries (CW, for example) or the model has no
//   table (Flex 6000, PowerSDR, Thetis), the value is sent as a raw index
//   0-20. Reading back maps the index to Hz with the same table; a tabled
//   model in an unmatched mode fails, as Hamlib's lookup returns EINVAL.
// - The TS-480 table has data-filter rows selected by menu EX045
//   (TOK_FUNC_FILTER_WIDTH_DATA, ts480.c:960); the TS-2000 and TS-590 do
//   not implement that menu, so Hamlib treats it as off.
// - kenwood_set_level first checks level_gran (kenwood.c:4001): TS-2000
//   and SDR-Console low 0-1000, TS-480/TS-590 low 0-2400, high 0-5000;
//   the Flex 6000 low 10-1000 and high 1000-5000 (flex6xxx.c:1371), which
//   with the raw 0-20 fallback leaves only SLOPE_LOW 10-20 settable.
//   PowerSDR and Thetis inherit NO_LVL_SLOPE_* (flex6xxx.c:1338), so no
//   range applies beyond the raw fallback.
// Hamlib's TS-2000 low table has a 1000 Hz row with data flag 10, which
// never matches (ts2000.c:225); it is kept so the lookup behaves the same.

extension KenwoodProtocol {

    /// Hamlib mode groups used by the slope tables.
    enum SlopeModeGroup: Sendable {
        case ssb, pktSSB, fm, pktFM, rtty, am, pktAM
    }

    struct SlopeEntry: Sendable {
        let modes: Set<SlopeModeGroup>
        let dataFilter: Int
        let value: Int
        let hz: Int
    }

    struct SlopeProfile: Sendable {
        let low: [SlopeEntry]?
        let high: [SlopeEntry]?
        let lowRange: ClosedRange<Int>?
        let highRange: ClosedRange<Int>?
        /// Whether the data-filter flag comes from menu EX045.
        let readsDataFilterMenu: Bool
    }

    static func slopeProfile(for model: String) -> SlopeProfile? {
        switch model {
        case "Kenwood TS-2000", "FlexRadio SDR-Console":
            return SlopeProfile(low: ts2000Low, high: ts2000High, lowRange: 0...1000, highRange: 0...5000,
                                readsDataFilterMenu: false)
        case "Kenwood TS-480SAT", "Kenwood TS-480HX":
            return SlopeProfile(low: ts480Low, high: ts480High, lowRange: 0...2400, highRange: 0...5000,
                                readsDataFilterMenu: true)
        case "Kenwood TS-590S", "Kenwood TS-590SG":
            return SlopeProfile(low: ts590Low, high: ts590High, lowRange: 0...2400, highRange: 0...5000,
                                readsDataFilterMenu: false)
        case "FlexRadio 6000-series":
            return SlopeProfile(low: nil, high: nil, lowRange: 10...1000, highRange: 1000...5000,
                                readsDataFilterMenu: false)
        case "FlexRadio PowerSDR", "FlexRadio Thetis":
            return SlopeProfile(low: nil, high: nil, lowRange: nil, highRange: nil, readsDataFilterMenu: false)
        default:
            return nil
        }
    }

    func setSlope(_ level: HamlibLevel, hz value: Int, profile: SlopeProfile) async throws {
        let isLow = level == .slopeLow
        if let range = isLow ? profile.lowRange : profile.highRange, !range.contains(value) {
            throw RigError.invalidParameter("\(level.rawValue) must be \(range.lowerBound) ... \(range.upperBound)")
        }
        var index: Int?
        if let table = isLow ? profile.low : profile.high, let group = try await slopeModeGroup() {
            let flag = try await slopeDataFilter(profile)
            let matching = table.filter { $0.modes.contains(group) && $0.dataFilter == flag }
            index = (matching.first { $0.hz >= value } ?? matching.last)?.value
        }
        if index == nil {
            guard (0...20).contains(value) else {
                throw RigError.invalidParameter("\(level.rawValue) raw index must be 0 ... 20 in this mode")
            }
            index = value
        }
        try await sendSetCommand(String(format: "%@%02d", isLow ? "SL" : "SH", index ?? 0))
    }

    func slope(_ level: HamlibLevel, profile: SlopeProfile) async throws -> Double {
        let isLow = level == .slopeLow
        let query = isLow ? "SL" : "SH"
        try await sendCommand(query)
        let reply = try await receiveResponse()
        guard reply.hasPrefix(query), let raw = Int(reply.dropFirst(2)) else { throw RigError.invalidResponse }
        guard let table = isLow ? profile.low : profile.high else { return Double(raw) }
        guard let group = try await slopeModeGroup() else {
            throw RigError.unsupportedOperation("\(level.rawValue) has no table entry for the current mode")
        }
        let flag = try await slopeDataFilter(profile)
        guard let entry = table.first(where: { $0.modes.contains(group) && $0.dataFilter == flag && $0.value == raw }) else {
            throw RigError.unsupportedOperation("\(level.rawValue) index \(raw) has no table entry for the current mode")
        }
        return Double(entry.hz)
    }

    /// The Hamlib mode group of the current mode, or nil when no slope
    /// table row can match it.
    private func slopeModeGroup() async throws -> SlopeModeGroup? {
        switch try await getModeInTransaction(vfo: .a) {
        case .usb, .lsb: return .ssb
        case .dataUSB, .dataLSB: return .pktSSB
        case .fm, .fmN: return .fm
        case .dataFM, .dataFMN: return .pktFM
        case .rtty, .rttyR: return .rtty
        case .am, .amN: return .am
        case .dataAM: return .pktAM
        default: return nil
        }
    }

    /// TOK_FUNC_FILTER_WIDTH_DATA: EX045 on the TS-480; a failed read
    /// counts as off, as Hamlib ignores the error.
    private func slopeDataFilter(_ profile: SlopeProfile) async throws -> Int {
        guard profile.readsDataFilterMenu else { return 0 }
        do {
            try await sendCommand("EX0450000")
            let reply = try await receiveResponse()
            guard reply.hasPrefix("EX0450000"), let flag = Int(reply.dropFirst(9)) else { return 0 }
            return flag
        } catch RigError.notConnected {
            throw RigError.notConnected
        } catch {
            return 0
        }
    }

    // MARK: - Tables

    private static let ssbFamily: Set<SlopeModeGroup> = [.ssb, .fm, .rtty]
    private static let allTabled: Set<SlopeModeGroup> = [.ssb, .rtty, .fm, .am]
    private static let ts590SSB: Set<SlopeModeGroup> = [.ssb, .pktSSB, .fm, .pktFM, .rtty]

    private static func rows(_ modes: Set<SlopeModeGroup>, _ flag: Int, _ hz: [Int]) -> [SlopeEntry] {
        hz.enumerated().map { SlopeEntry(modes: modes, dataFilter: flag, value: $0.offset, hz: $0.element) }
    }

    static let ts2000High: [SlopeEntry] =
        rows(ssbFamily, 0, [1400, 1600, 1800, 2000, 2200, 2400, 2600, 2800, 3000, 3400, 4000, 5000])
        + rows([.am], 0, [2500, 3000, 4000, 5000])
        + rows(allTabled, 1, [170, 1930, 2160])

    static let ts2000Low: [SlopeEntry] =
        rows(ssbFamily, 0, [0, 50, 100, 200, 300, 400, 500, 600, 700, 800, 900])
        + [SlopeEntry(modes: ssbFamily, dataFilter: 10, value: 1, hz: 1000)]
        + rows([.am], 0, [0, 100, 200, 500])
        + rows(allTabled, 1, [2500, 1000])

    static let ts480High: [SlopeEntry] =
        rows(ssbFamily, 0, [1000, 1200, 1400, 1600, 1800, 2000, 2200, 2400, 2600, 2800, 3000, 3400, 4000, 5000])
        + rows([.am], 0, [2500, 3000, 4000, 5000])
        + rows(allTabled, 1, [1000, 1500, 2210])

    static let ts480Low: [SlopeEntry] =
        rows(ssbFamily, 0, [0, 50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000])
        + rows([.am], 0, [0, 100, 200, 500])
        + rows(allTabled, 1, [50, 100, 250, 500, 1000, 1500, 2400])

    static let ts590High: [SlopeEntry] =
        rows(ts590SSB, 0, [1000, 1200, 1400, 1600, 1800, 2000, 2200, 2400, 2600, 2800, 3000, 3400, 4000, 5000])
        + rows([.am, .pktAM], 0, [2500, 3000, 4000, 5000])

    static let ts590Low: [SlopeEntry] =
        rows(ts590SSB, 0, [0, 50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000])
        + rows([.am, .pktAM], 0, [0, 100, 200, 300])
}
