import Foundation

/// Parser for rigctld protocol commands.
///
/// Parses both compact single-character commands and verbose backslash-prefixed long commands.
/// Handles parameter extraction and validation according to rigctld protocol specifications.
///
/// ## Command Formats
///
/// ### Single-Character Commands
/// ```
/// F 14230000        # Set frequency to 14.230 MHz
/// f                 # Get frequency
/// M USB 2400        # Set mode to USB with 2400 Hz passband
/// m                 # Get mode
/// T 1               # Enable PTT
/// t                 # Get PTT status
/// ```
///
/// ### Long Commands (Backslash Prefix)
/// ```
/// \set_freq 14230000
/// \get_freq
/// \set_mode USB 2400
/// \get_mode
/// \set_ptt 1
/// \get_ptt
/// ```
///
/// ## Usage
/// ```swift
/// let parser = RigctldCommandParser()
/// let command = try parser.parse("F 14230000")
/// // Returns: .setFrequency(hz: 14230000)
/// ```
public struct RigctldCommandParser {
    /// Errors that can occur during command parsing
    public enum ParseError: Error, CustomStringConvertible {
        /// Unknown command
        case unknownCommand(String)

        /// Missing required parameter
        case missingParameter(String)

        /// Invalid parameter value
        case invalidParameter(String, value: String)

        /// Malformed command
        case malformedCommand(String)

        public var description: String {
            switch self {
            case .unknownCommand(let cmd):
                return "Unknown command: '\(cmd)'"
            case .missingParameter(let param):
                return "Missing required parameter: \(param)"
            case .invalidParameter(let param, let value):
                return "Invalid value '\(value)' for parameter: \(param)"
            case .malformedCommand(let reason):
                return "Malformed command: \(reason)"
            }
        }
    }

    /// Creates a new parser. Stateless — one shared instance is fine.
    public init() {}

    /// Canonical VFO name strings a client may prepend to any
    /// command that isn't `ARG_NOVFO`, exactly as Hamlib's
    /// `rig_parse_vfo` (`src/misc.c:616`) accepts them.
    /// Case-sensitive per Hamlib: `VFOA` uppercase but `Main` /
    /// `Sub` mixed-case, `currVFO` mixed.
    ///
    /// Deliberately excludes the `"1"` gpredict alias listed at
    /// `misc.c:635`. That alias exists only for `set_vfo 1` (a `V`
    /// command, which takes VFO as its semantic arg and is exempt
    /// from stripping). Including it here would mis-classify the
    /// `1` in bare `T 1` / `S 1` as a VFO prefix, breaking every
    /// non-vfo-opt client. Hamlib itself filters non-alpha VFO
    /// tokens out earlier in `rigctl_parse.c:1442`, so declining
    /// `"1"` here matches real rigctld's effective behavior on the
    /// commands we strip on.
    ///
    /// netrigctl clients send the alpha VFO names when `vfo_opt=1`,
    /// which they enable automatically when the server's
    /// `\dump_state` payload advertises more than one VFO (v1.2.12
    /// does, for any radio with `hasVFOB: true`). Direwolf's
    /// `PTT RIG 2` path is the specific caller flagged by
    /// macwinlink-releases#54.
    static let vfoNames: Set<String> = [
        "VFOA", "VFOB", "VFOC",
        "currVFO", "VFO",
        "MEM",
        "Main", "MainA", "MainB", "MainC",
        "Sub", "SubA", "SubB", "SubC",
        "TX", "RX",
        "None", "otherVFO", "AllVFOs",
    ]

    /// Short-form command letters whose Hamlib command-table entry
    /// does *not* carry `ARG_NOVFO` — i.e. the ones that accept a
    /// leading canonical VFO argument under `vfo_opt=1`.
    /// Cross-checked against `tests/rigctl_parse.c` lines ~287-352:
    /// F/f, M/m, I/i, X/x, S/s, L/l, U/u, T/t, Y/y, J/j, Z/z, and
    /// G (vfo_op) / g (scan), which are `ARG_IN` without `ARG_NOVFO`
    /// (rigctl_parse.c:346-347). `V`/`v` take the VFO as their own
    /// semantic arg; `b` and the dump/power/probe families are `ARG_NOVFO`.
    static let shortFormsAcceptingLeadingVFO: Set<Character> = [
        "F", "f", "M", "m", "I", "i", "X", "x", "S", "s",
        "L", "l", "U", "u", "T", "t", "Y", "y", "J", "j", "Z", "z",
    ]

    /// Long-form command names whose Hamlib command-table entry
    /// does *not* carry `ARG_NOVFO`. Same rules as the short-form
    /// set, expressed as the `\set_*` / `\get_*` names netrigctl
    /// actually sends over the wire.
    static let longFormsAcceptingLeadingVFO: Set<String> = [
        "set_freq", "get_freq",
        "set_mode", "get_mode",
        "set_split_freq", "get_split_freq",
        "set_split_mode", "get_split_mode",
        "set_split_vfo", "get_split_vfo",
        "set_level", "get_level",
        "set_func", "get_func",
        "set_ptt", "get_ptt",
        "set_ant", "get_ant",
        "set_rit", "get_rit", "set_xit", "get_xit",
    ]

    /// Parses a signed RIT/XIT offset in Hz.
    static func parseOffset(_ value: String?, name: String) throws -> Int {
        guard let value else { throw ParseError.missingParameter(name) }
        guard let hz = Int(value) else { throw ParseError.invalidParameter(name, value: value) }
        return hz
    }

    /// If `args.first` matches a canonical Hamlib VFO name, pop it
    /// off and return the token; otherwise leave `args` untouched
    /// and return nil.
    ///
    /// SwiftRigControl's `RigController` operates on a single active
    /// VFO at a time, so the returned token is discarded by callers
    /// — antenna and receiver-setting commands retain targets separately.
    /// For the remaining commands, the point of the strip is wire compatibility with clients
    /// that honor the `vfo_opt=1` handshake, not per-VFO routing
    /// inside the library. A future v1.3 could plumb the VFO through
    /// as an optional field on the affected `RigctldCommand` cases.
    static func stripLeadingVFO(_ args: inout [String]) -> String? {
        guard let first = args.first, vfoNames.contains(first) else { return nil }
        args.removeFirst()
        return first
    }

    /// Parse a command string into a RigctldCommand
    ///
    /// - Parameter input: Command string (e.g., "F 14230000" or "\set_freq 14230000")
    /// - Returns: Parsed command
    /// - Throws: ParseError if command is invalid or malformed
    public func parse(_ input: String) throws -> RigctldCommand {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmed.isEmpty else {
            throw ParseError.malformedCommand("Empty command")
        }

        // Check if this is a long command (starts with backslash)
        if trimmed.hasPrefix("\\") {
            if let command = try parseRawCommand(long: String(trimmed.dropFirst())) { return command }
            return try parseLongCommand(String(trimmed.dropFirst()))
        } else {
            if let command = try parseRawCommand(short: trimmed) { return command }
            return try parseShortCommand(trimmed)
        }
    }
}
