import Foundation
import RigControl

/// Command-line options shared by every Bench170 subcommand.
struct Options {
    var subcommand = ""
    var radioName: String?
    var serial: String?
    var baud: Int?
    var lan: String?
    var quiet = false
    var values: [String: String] = [:]
    var flags: Set<String> = []

    /// Flags that take no value.
    static let booleanFlags: Set<String> = [
        "--quiet", "--confirm-write", "--enable-transceive", "--poll", "--no-listen",
        "--leave-sat-on", "--help", "-h",
    ]

    /// Subcommand options that take a value (`--radio`, `--serial`,
    /// `--baud` and `--lan` are parsed separately). Anything else is refused.
    static let valueOptions: Set<String> = [
        "--amplitudes", "--band", "--bank", "--channel", "--channels", "--diff",
        "--downlink", "--end", "--ignore", "--in", "--interval", "--out",
        "--seconds", "--stop-bits", "--uplink", "--uplink-band",
    ]

    static func parse(_ arguments: [String]) throws -> Options {
        var o = Options()
        var i = 0
        while i < arguments.count {
            let a = arguments[i]
            if Self.booleanFlags.contains(a) {
                o.flags.insert(a)
                if a == "--quiet" { o.quiet = true }
            } else if a.hasPrefix("-") {
                guard i + 1 < arguments.count else { throw BenchError.usage("\(a) needs a value") }
                let v = arguments[i + 1]
                switch a {
                case "--radio", "-r": o.radioName = v
                case "--serial", "-s": o.serial = v
                case "--baud", "-b":
                    guard let b = Int(v) else { throw BenchError.usage("bad --baud \(v)") }
                    o.baud = b
                case "--lan", "-l": o.lan = v
                case _ where Self.valueOptions.contains(a): o.values[a] = v
                default:
                    // Refused before any port opens: a misspelt option used to
                    // be stored and never read, so the run went ahead without it
                    // (as `RigctldEmulator --stop-bits 1` ran a K2 at 8-N-2).
                    throw BenchError.usage("unknown option \(a)")
                }
                i += 1
            } else if o.subcommand.isEmpty {
                o.subcommand = a
            } else {
                throw BenchError.usage("unexpected argument \(a)")
            }
            i += 1
        }
        return o
    }

    func has(_ flag: String) -> Bool { flags.contains(flag) }

    func string(_ key: String) -> String? { values[key] }

    func int(_ key: String, default value: Int) throws -> Int {
        guard let s = values[key] else { return value }
        guard let n = Int(s) else { throw BenchError.usage("bad \(key) \(s)") }
        return n
    }

    func double(_ key: String, default value: Double) throws -> Double {
        guard let s = values[key] else { return value }
        guard let n = Double(s) else { throw BenchError.usage("bad \(key) \(s)") }
        return n
    }

    /// `--uplink-band` for `sat-tx` (required): the band the caller expects
    /// the IC-9700 to transmit on.
    func uplinkBand() throws -> UplinkBand {
        guard let name = values["--uplink-band"] else {
            throw BenchError.usage("sat-tx needs --uplink-band \(UplinkBand.names) (the band the dummy load is on)")
        }
        guard let band = UplinkBand(rawValue: name) else {
            throw BenchError.usage("bad --uplink-band \(name) (use \(UplinkBand.names))")
        }
        return band
    }

    /// `A...B`, `A-B` or `A`.
    func range(_ key: String) throws -> ClosedRange<Int> {
        guard let s = values[key] else { throw BenchError.usage("\(key) is required") }
        let parts = s.replacingOccurrences(of: "...", with: "-").split(separator: "-").map(String.init)
        guard let lo = parts.first.flatMap({ Int($0) }),
              let hi = (parts.count > 1 ? Int(parts[1]) : lo), lo <= hi else {
            throw BenchError.usage("bad \(key) \(s) (use A...B)")
        }
        return lo...hi
    }
}

/// An IC-9700 band, as `sat-tx --uplink-band` names it (the `IcomMemoryBand`
/// names), with the band edges of the IC-9700 (144-148, 430-450, 1240-1300 MHz).
enum UplinkBand: String, CaseIterable {
    case vhf144, uhf430, shf1200

    static var names: String { allCases.map(\.rawValue).joined(separator: "|") }

    var range: ClosedRange<UInt64> {
        switch self {
        case .vhf144: 144_000_000...148_000_000
        case .uhf430: 430_000_000...450_000_000
        case .shf1200: 1_240_000_000...1_300_000_000
        }
    }
}

enum BenchError: Error, CustomStringConvertible {
    case usage(String)
    case refused(String)
    case failed(String)

    var description: String {
        switch self {
        case .usage(let m): "usage: \(m)"
        case .refused(let m): "refused: \(m)"
        case .failed(let m): m
        }
    }
}

/// Resolves `--radio` the way `RigctldEmulator -r` does, plus the TH-D72A.
func resolveRadio(_ name: String) -> RadioDefinition? {
    switch name.uppercased() {
    case "IC-9700", "IC9700", "9700": .Icom.ic9700()
    case "IC-7610", "IC7610", "7610": .Icom.ic7610()
    case "IC-7300", "IC7300", "7300": .Icom.ic7300()
    case "IC-7600", "IC7600", "7600": .Icom.ic7600()
    case "IC-7100", "IC7100", "7100": .Icom.ic7100()
    case "IC-705", "IC705", "705": .Icom.ic705()
    case "IC-7300MK2", "IC7300MK2", "7300MK2": .Icom.ic7300MK2()
    case "IC-7760", "IC7760", "7760": .Icom.ic7760()
    case "IC-905", "IC905", "905": .Icom.ic905()
    case "ID-51", "ID51", "51": .Icom.id51()
    case "K2": .Elecraft.k2
    case "TH-D72A", "THD72A", "TH-D72", "THD72", "D72": .Kenwood.thd72A
    default: nil
    }
}

let usageText = """
Bench170: drives the library rows of Documentation/BENCH_RUN_SHEET_v1.7.0.md.

Usage: Bench170 <subcommand> --radio <MODEL> (--serial <PORT> [--baud N] [--stop-bits 1|2] | --lan <host[:port]>) [options]

Every run prints the wire (TX / RX, stderr) unless --quiet. Results are PASS / FAIL / RECORD /
NOTE lines on stdout; the exit status is 1 when anything FAILed. The radio is always disconnected
and anything the subcommand changed is put back. LAN credentials: ICOM_LAN_USER / ICOM_LAN_PASSWORD.

MODEL: IC-9700, IC-7610, IC-7300, IC-7300MK2, IC-7600, IC-7100, IC-705, IC-7760, IC-905, ID-51,
       K2, TH-D72A

Subcommands (bench sheet rows in brackets):
  id                                      read frequency and mode (port identification)
  ifshift                                 [1.5] refused unsent without IF shift; else set 50, read back, restore
  refusals                                [1.6 5.5 5.6 7.2] K2 / TH-D72A memory refusals, no bytes sent
  health [--seconds 60] [--interval 5]    [3.7] health monitor; FAIL on any 07 select frame
  mem-export --channels A...B [--out F] [--diff F [--ignore field,field]]
                                          [5.1 5.3 5.4 6.1 7.1] export, print, save, diff
  mem-import --in F --confirm-write       [5.2 5.4] WRITES memory channels (never clears)
  mem-read --channel N [--bank a..e | --band vhf144|uhf430|shf1200]
                                          [6.1 8.9] read one channel (read only)
  mem-cross --channel N --band vhf144|uhf430|shf1200 --confirm-write
                                          IC-9700: cross tones refused; WRITES tone types 0-3 to a scratch channel, restores it
  listen [--seconds 30] [--enable-transceive] [--poll] [--no-listen]
                                          [8.1 8.2 8.6 8.17] unsolicited updates and polling
  scope [--seconds 30] [--end stop|cancel|disconnect] [--poll] [--amplitudes 475]
                                          [8.4 8.5 8.6] spectrum scope sweeps
  doppler [--downlink HZ] [--uplink HZ] [--seconds 30] [--leave-sat-on]
                                          [8.7] SAT mode, Doppler pair, simulated pass
  ptt-latency                             [8.3] KEYS: needs RIGCONTROL_PTT_CONFIRM=<radio>
  sat-tx --uplink-band vhf144|uhf430|shf1200 [--leave-sat-on]
                                          [8.8] KEYS: needs RIGCONTROL_PTT_CONFIRM=<radio>; refuses
                                          unless Sub (the SAT transmit band) reads in --uplink-band

Examples:
  Bench170 ifshift --radio IC-7600 --serial /dev/cu.usbserial-141320 --baud 19200
  Bench170 mem-export --radio IC-7600 --serial $IC7600_SERIAL_PORT --channels 10...11 --out ch.json
  Bench170 scope --radio IC-9700 --lan 192.168.1.50 --seconds 30 --end cancel
"""
