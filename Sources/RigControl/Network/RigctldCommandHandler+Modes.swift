import Foundation

// MARK: - rigctld `\get_modes` and `\get_mode_bandwidths`
//
// Hamlib 11a3d065b (rigctl_parse.c:3509-3633 at 814b01163):
//
// - `get_modes` (ARG_OUT) prints `rig_strrmodes` of the mode list, which
//   walks `mode_str` (misc.c:461-516) and so prints aliases too (`CWR CW-R`,
//   `PKTLSB PKTUSB LSB-D USB-D`), then `Bandwidths:` and one record per mode
//   in RIG_MODE bit order: `\t<mode>\tNormal: <f>,\tNarrow: <f>,\tWide: <f>`.
//   Widths print through `sprintf_freq` (misc.c:388: `%.1f Hz`, `%.4f kHz`,
//   `%.7f MHz`). With `,` as the reply separator the column separator is a
//   bare tab, so commas only end records.
// - `get_mode_bandwidths <mode>` (ARG_IN, so default mode ends `RPRT 0`)
//   prints `Mode=`, `Normal=<n>Hz`, `Narrow=`, `Wide=`, or nothing for a mode
//   the radio lacks.
//
// The widths come from the backend's filter list (`rig_passband_normal`,
// `_narrow`, `_wide`, rig.c:3947-4080 at ba5c3640c, through
// `rigctl_mode_bandwidths`, rigctl_parse.c:3516-3560), the same list
// `dump_state` prints. For the radios in Hamlib's catalog the list is the
// backend's own `.filters` (``HamlibFilterManifest``, generated from rigctl
// `-u`), so Normal / Narrow / Wide match rigctld for that model. Any other
// radio gets one entry per supported mode with the nominal width `m`
// reports (``RigctldCommandHandler/defaultPassband(for:)``): Normal only,
// Narrow and Wide 0, as Hamlib computes for such a list.

extension RigctldCommandHandler {

    /// One `mode_str` row: the RIG_MODE bit and the name Hamlib prints.
    struct HamlibModeName: Sendable {
        let bit: Int
        let name: String
    }

    /// Hamlib `mode_str`, in table order (misc.c:461-516 at 814b01163).
    static let hamlibModeNames: [HamlibModeName] = [
        (0, "AM"), (22, "AM-D"), (1, "CW"), (2, "USB"), (3, "LSB"), (4, "RTTY"), (5, "FM"),
        (12, "FM-D"), (6, "WFM"), (7, "CWR"), (7, "CW-R"), (8, "RTTYR"), (8, "RTTY-R"),
        (9, "AMS"), (10, "PKTLSB"), (11, "PKTUSB"), (10, "LSB-D"), (11, "USB-D"), (12, "PKTFM"),
        (34, "PKTFMN"), (13, "ECSSUSB"), (14, "ECSSLSB"), (15, "FAX"), (16, "SAM"), (17, "SAL"),
        (18, "SAH"), (19, "DSB"), (21, "FMN"), (22, "PKTAM"), (23, "P25"), (24, "D-STAR"),
        (25, "DPMR"), (26, "NXDN-VN"), (27, "NXDN-N"), (28, "DCR"), (29, "AMN"), (30, "PSK"),
        (31, "PSKR"), (33, "C4FM"), (35, "SPEC"), (36, "CWN"), (37, "IQ"), (38, "ISBUSB"),
        (39, "ISBLSB"), (43, "LSBD1"), (44, "LSBD2"), (45, "LSBD3"), (40, "USBD1"),
        (41, "USBD2"), (42, "USBD3"),
    ].map { HamlibModeName(bit: $0.0, name: $0.1) }

    /// `rig_parse_mode`: the bit for an exact (case-sensitive) name.
    static func hamlibModeBit(named name: String) -> Int? {
        hamlibModeNames.first { $0.name == name }?.bit
    }

    /// `rig_strrmode`: the first name for a bit.
    static func hamlibModeName(bit: Int) -> String? {
        hamlibModeNames.first { $0.bit == bit }?.name
    }

    /// `modes` in Hamlib's mode-bit order, as `rig_sprintf_mode` lists a mask
    /// (lowest `RIG_MODE_*` bit first, `src/sprintflst.c:99-127` at
    /// `ba5c3640c`), so lists built from a `Set` print the same way every
    /// run. Modes with no Hamlib name come last, by rigctld name.
    func hamlibOrderedModes(_ modes: Set<Mode>) -> [Mode] {
        modes.map { (mode: $0, name: formatMode($0)) }
            .sorted { a, b in
                let bitA = Self.hamlibModeBit(named: a.name) ?? Int.max
                let bitB = Self.hamlibModeBit(named: b.name) ?? Int.max
                return bitA != bitB ? bitA < bitB : a.name < b.name
            }
            .map(\.mode)
    }

    /// The radio's modes as a Hamlib RIG_MODE mask (Hamlib's `mode_list`):
    /// what `get_modes` lists and what `dump_state` prints on every range line.
    ///
    /// For a radio in Hamlib's catalog it is that backend's `mode_list`, the
    /// OR of its range-list modes (rig.c:1329-1357 at ba5c3640c;
    /// ``HamlibModeListManifest``), so a netrigctl client, which rebuilds
    /// `mode_list` from the range lines (netrigctl.c:694-705), sees the modes
    /// rigctld would list. That can differ from `supportedModes` (the IC-7100
    /// receives WFM; Hamlib's ic7100.c:35-38 does not list it); the bridge
    /// still accepts any supported mode on `M`. Any other radio uses its
    /// supported modes.
    func hamlibModeMask() async -> UInt64 {
        if let mask = HamlibModeListManifest.entries[rigController.radio.fullName] { return mask }
        var mask: UInt64 = 0
        for mode in await rigController.capabilities.supportedModes {
            if let bit = Self.hamlibModeBit(named: formatMode(mode)) { mask |= UInt64(1) << UInt64(bit) }
        }
        return mask
    }

    /// The filter list `dump_state` prints and the passband helpers read:
    /// the Hamlib backend's `.filters` for this model, else one entry per
    /// supported mode at its nominal width.
    func hamlibFilterList() async -> [HamlibFilterManifest.Filter] {
        if let filters = HamlibFilterManifest.entries[rigController.radio.fullName] { return filters }
        var filters: [HamlibFilterManifest.Filter] = []
        var seen: UInt64 = 0
        for mode in hamlibOrderedModes(await rigController.capabilities.supportedModes) {
            guard let bit = Self.hamlibModeBit(named: formatMode(mode)) else { continue }
            let mask = UInt64(1) << UInt64(bit)
            guard seen & mask == 0 else { continue }
            seen |= mask
            filters.append(.init(modes: mask, width: defaultPassband(for: mode)))
        }
        return filters
    }

    /// `rig_passband_normal` (rig.c:3947-3980): the first filter for the
    /// mode, CWR and RTTYR looked up as CW and RTTY.
    static func passbandNormal(_ mode: UInt64, in filters: [HamlibFilterManifest.Filter]) -> Int {
        var mode = mode
        if mode == cwrMask { mode = cwMask }
        if mode == rttyrMask { mode = rttyMask }
        return filters.first { $0.modes & mode != 0 }?.width ?? 0
    }

    /// `rig_passband_narrow` / `_wide` (rig.c:3997-4080): the first later
    /// filter for the mode narrower (wider) than the first one, else 0.
    static func passband(_ mode: UInt64, wider: Bool, in filters: [HamlibFilterManifest.Filter]) -> Int {
        guard let first = filters.firstIndex(where: { $0.modes & mode != 0 }) else { return 0 }
        let normal = filters[first].width
        return filters[(first + 1)...].first {
            $0.modes & mode != 0 && (wider ? $0.width > normal : $0.width < normal)
        }?.width ?? 0
    }

    private static let cwMask: UInt64 = 1 << 1
    private static let rttyMask: UInt64 = 1 << 4
    private static let cwrMask: UInt64 = 1 << 7
    private static let rttyrMask: UInt64 = 1 << 8

    /// `rigctl_mode_bandwidths` (rigctl_parse.c:3516-3560 at ba5c3640c), or
    /// `nil` when Normal is 0 (the mode is skipped).
    static func bandwidths(bit: Int, modes: UInt64, filters: [HamlibFilterManifest.Filter])
        -> (normal: Int, narrow: Int, wide: Int)? {
        let mode = UInt64(1) << UInt64(bit)
        guard modes & mode != 0 else { return nil }
        let normal = passbandNormal(mode, in: filters)
        guard normal != 0 else { return nil }
        var lookup = mode
        if mode == cwrMask || mode == rttyrMask {
            // A reverse mode with its own filters uses them (RIG_FLT_ANY aside).
            var narrow = 0, wide = 0, hasReverseFilter = false
            for filter in filters where filter.modes & mode != 0 && filter.width != 0 {
                hasReverseFilter = true
                if narrow == 0 && filter.width < normal {
                    narrow = filter.width
                } else if wide == 0 && filter.width > normal {
                    wide = filter.width
                }
            }
            if hasReverseFilter { return (normal, narrow, wide) }
            lookup = mode == cwrMask ? cwMask : rttyMask
        }
        return (normal, passband(lookup, wider: false, in: filters), passband(lookup, wider: true, in: filters))
    }

    /// `sprintf_freq` (misc.c:388 at 814b01163).
    static func hamlibFrequencyText(_ hz: Int) -> String {
        let magnitude = abs(hz)
        let value = Double(hz)
        if magnitude >= 1_000_000_000 { return String(format: "%.10f GHz", value / 1e9) }
        if magnitude >= 1_000_000 { return String(format: "%.7f MHz", value / 1e6) }
        if magnitude >= 1_000 { return String(format: "%.4f kHz", value / 1e3) }
        return String(format: "%.1f Hz", value)
    }

    func executeModeCommand(_ command: RigctldCommand) async -> RigctldResponse {
        let modes = await hamlibModeMask()
        let filters = await hamlibFilterList()
        switch command {
        case .getModes:
            let names = Self.hamlibModeNames.filter { modes & (UInt64(1) << UInt64($0.bit)) != 0 }.map(\.name)
            // An empty mask prints "NONE" (misc.c:586-590).
            var lines = [names.isEmpty ? "NONE" : names.joined(separator: " "), "Bandwidths:"]
            let column = Self.requestSeparator == "," ? "\t" : ",\t"
            for bit in 0..<63 {
                guard let width = Self.bandwidths(bit: bit, modes: modes, filters: filters),
                      let name = Self.hamlibModeName(bit: bit) else { continue }
                lines.append("\t\(name)\tNormal: \(Self.hamlibFrequencyText(width.normal))"
                             + "\(column)Narrow: \(Self.hamlibFrequencyText(width.narrow))"
                             + "\(column)Wide: \(Self.hamlibFrequencyText(width.wide))")
            }
            return RigctldResponse(data: lines, command: command)
        case .getModeBandwidths(let mode):
            guard let bit = Self.hamlibModeBit(named: mode),
                  let width = Self.bandwidths(bit: bit, modes: modes, filters: filters),
                  let name = Self.hamlibModeName(bit: bit) else {
                return .ok(command: command)
            }
            return RigctldResponse(data: ["Mode=\(name)", "Normal=\(width.normal)Hz",
                                          "Narrow=\(width.narrow)Hz", "Wide=\(width.wide)Hz"], command: command)
        default:
            return .error(.notSupported, command: command)
        }
    }
}
