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
// `_narrow`, `_wide`, rig.c:3852-3990). SwiftRigControl does not model each
// radio's filter list, so the bridge's list holds one entry per mode: the
// nominal width `m` reports (``RigctldCommandHandler/defaultPassband(for:)``).
// Hamlib's algorithm over such a list gives Narrow and Wide 0, and CWR/RTTYR
// fall back to CW/RTTY (rigctl_parse.c:3509-3561). Divergence: a real Hamlib
// backend lists the radio's own narrow and wide filters.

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

    /// The radio's modes by Hamlib bit, with the nominal width of each.
    func hamlibModeWidths() async -> [Int: Int] {
        var widths: [Int: Int] = [:]
        for mode in await rigController.capabilities.supportedModes {
            guard let bit = Self.hamlibModeBit(named: formatMode(mode)), widths[bit] == nil else { continue }
            widths[bit] = defaultPassband(for: mode)
        }
        return widths
    }

    /// `rigctl_mode_bandwidths` over a filter list with one entry per mode.
    static func bandwidths(bit: Int, in widths: [Int: Int]) -> (normal: Int, narrow: Int, wide: Int)? {
        guard let normal = widths[bit], normal != 0 else { return nil }
        return (normal, 0, 0)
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
        let widths = await hamlibModeWidths()
        switch command {
        case .getModes:
            let names = Self.hamlibModeNames.filter { widths[$0.bit] != nil }.map(\.name)
            // An empty mask prints "NONE" (misc.c:586-590).
            var lines = [names.isEmpty ? "NONE" : names.joined(separator: " "), "Bandwidths:"]
            let column = Self.requestSeparator == "," ? "\t" : ",\t"
            for bit in 0..<63 {
                guard let width = Self.bandwidths(bit: bit, in: widths),
                      let name = Self.hamlibModeName(bit: bit) else { continue }
                lines.append("\t\(name)\tNormal: \(Self.hamlibFrequencyText(width.normal))"
                             + "\(column)Narrow: \(Self.hamlibFrequencyText(width.narrow))"
                             + "\(column)Wide: \(Self.hamlibFrequencyText(width.wide))")
            }
            return RigctldResponse(data: lines, command: command)
        case .getModeBandwidths(let mode):
            guard let bit = Self.hamlibModeBit(named: mode),
                  let width = Self.bandwidths(bit: bit, in: widths),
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
