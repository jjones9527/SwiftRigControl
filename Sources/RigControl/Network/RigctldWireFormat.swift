import Foundation

// MARK: - rigctld response framing
//
// Hamlib rigctld frames every reply from two facts about the command
// (rigctl_parse.c, `test_list` and rigctl_parse() return handling,
// lines 2587-2631 and 2757-2777):
//
// - Default mode: a successful command with no output arguments ends with
//   `RPRT 0`; a getter (flags include ARG_OUT) prints only its values.
//   `chk_vfo` never prints `RPRT`. Errors always print `RPRT <code>`.
// - Extended mode (`+` prefix, or `;` `|` `,` as the separator): a header
//   `name:[ VFO][ args]<sep>`, each value as `Label: value<sep>`, then
//   `RPRT <code>`. `chk_vfo` prints only `ChkVFO: <n>`.
//
// Labels are those each Hamlib action prints (cmd->argN); `get_level`,
// `get_func` and `dump_state` print unlabeled values. Verified against
// Hamlib 49d0aeb rigctld with Scripts/hamlib-bridge-diff.py.

struct RigctldWireFormat {

    /// Whether the command has output arguments (Hamlib ARG_OUT), which
    /// suppresses `RPRT 0` after a successful default-mode reply.
    static func hasOutput(_ name: String) -> Bool {
        outputLabels[name] != nil || unlabeledOutput.contains(name)
    }

    /// Labels for each output value in extended mode.
    static func labels(for command: RigctldCommand) -> [String]? {
        if case .getReceiverSetting(let setting, _) = command { return [setting.fieldLabel] }
        return outputLabels[command.longName]
    }

    /// ARG_OUT commands and the labels their actions print.
    static let outputLabels: [String: [String]] = [
        "get_freq": ["Frequency"],
        "get_mode": ["Mode", "Passband"],
        "get_vfo": ["VFO"],
        "get_ptt": ["PTT"],
        "get_dcd": ["DCD"],
        "get_split_vfo": ["Split", "TX VFO"],
        "get_split_freq": ["TX Frequency"],
        "get_split_mode": ["TX Mode", "TX Passband"],
        "get_split_freq_mode": ["TX Frequency", "TX Mode", "TX Passband"],
        "get_rit": ["RIT"],
        "get_xit": ["XIT"],
        "get_ant": ["AntCurr", "Option", "AntTx", "AntRx"],
        "get_powerstat": ["Power Status"],
        "power2mW": ["Power mW"],
        "mW2power": ["Power [0.0..1.0]"],
        "get_ts": ["Tuning Step"],
        "get_mem": ["Memory#"],
        "get_rptr_shift": ["Repeater Shift"],
        "get_rptr_offs": ["Repeater Offset"],
        "get_ctcss_tone": ["CTCSS Tone"],
        "get_dcs_code": ["DCS Code"],
        "get_ctcss_sql": ["CTCSS Squelch"],
        "get_dcs_sql": ["DCS Squelch"],
        "get_trn": ["Transceive"],
        "get_info": ["Info"],
        "get_vfo_list": ["VFOs"],
        "get_modes": ["Modes"],
        "get_vfo_info": ["Freq", "Mode", "Width", "Split", "SatMode"],
    ]

    /// ARG_OUT commands whose values print without labels.
    // `get_parm` is ARG_IN1 | ARG_OUT2 (rigctl_parse.c:345). Bench 2026-12-30:
    // the bridge ended `\get_parm TIME` with a stray `RPRT 0`; rigctld 4.7.2
    // prints the value alone.
    static let unlabeledOutput: Set<String> = ["get_level", "get_func", "get_parm", "dump_state", "get_rig_info"]

    /// Non-ARG_OUT commands that still print labeled values in extended mode.
    static let labeledWithoutOutputFlag: [String: [String]] = [
        "get_lock_mode": ["Locked"],
    ]

    /// Formats a reply the way Hamlib rigctld does.
    /// - Parameters:
    ///   - response: Handler result.
    ///   - request: Parsed request (prefix, VFO token and raw arguments).
    ///   - vfoMode: The session's `vfo_opt`.
    ///   - includeHeader: False when the extended header has already been
    ///     sent, ahead of a command's prompts (`set_channel`).
    static func format(_ response: RigctldResponse, request: RigctldRequest?, vfoMode: Bool,
                       includeHeader: Bool = true) -> String {
        let command = response.command ?? request?.command
        let name = command?.longName ?? ""
        let extended = request?.extended ?? false

        // send_cmd prints its own text: `Reply: ` in extended mode, then the
        // reply; RPRT follows in extended mode or on error (ARG_OUT2,
        // rigctl_parse.c:6240-6245 at 814b01163).
        if let raw = response.rawReply {
            guard extended, let request else {
                return raw + (response.returnCode == .ok ? "" : response.returnCode.description + "\n")
            }
            let header = includeHeader ? header(name: name, request: request, vfoMode: vfoMode) : ""
            return header + "Reply: " + raw + response.returnCode.description + "\n"
        }

        if command == .checkVFO {
            let value = response.data.first ?? (vfoMode ? "1" : "0")
            guard response.returnCode == .ok else { return response.rprtLine + "\n" }
            return extended ? "ChkVFO: \(value)\n" : "\(value)\n"
        }

        guard extended, let request else {
            var output = ""
            if response.returnCode == .ok {
                output += response.data.map { $0 + "\n" }.joined()
                if !hasOutput(name) && !response.suppressRPRTTrailer {
                    output += "RPRT 0\n"
                }
            } else {
                output += response.rprtLine + "\n"
            }
            return output
        }

        let sep = String(request.separator)
        var output = includeHeader ? header(name: name, request: request, vfoMode: vfoMode) : ""
        if response.returnCode == .ok {
            let labels = command.flatMap(labels(for:)) ?? labeledWithoutOutputFlag[name]
            for (index, value) in response.data.enumerated() {
                if let labels, index < labels.count {
                    output += "\(labels[index]): \(value)" + sep
                } else {
                    output += value + sep
                }
            }
        }
        output += response.rprtLine + "\n"
        return output
    }

    /// The extended header, `name:[ VFO][ args]<sep>` (rigctl_parse.c:2680-2723
    /// at 814b01163): with `vfo_opt` the VFO follows the name and the first
    /// argument is joined with `:`; at most three arguments are echoed.
    static func header(name: String, request: RigctldRequest, vfoMode: Bool) -> String {
        var header = name + ":"
        if vfoMode { header += " " + (request.vfo ?? "currVFO") }
        for (index, argument) in request.arguments.prefix(3).enumerated() {
            header += (index == 0 && vfoMode) ? ":" + argument : " " + argument
        }
        return header + String(request.separator)
    }
}

/// A parsed rigctld request line: the command plus the framing details
/// Hamlib echoes in extended replies.
public struct RigctldRequest: Sendable, Equatable {
    /// The command.
    public let command: RigctldCommand
    /// Whether the line used the extended-response prefix (`+`, `;`, `|`, `,`).
    public let extended: Bool
    /// Extended-response separator (`\n` for `+`).
    public let separator: Character
    /// Leading VFO token, when the client sent one.
    public let vfo: String?
    /// Arguments after the command name and VFO token, as sent.
    public let arguments: [String]

    /// Parses one request line, including Hamlib's per-command prefix.
    ///
    /// ```swift
    /// let request = try RigctldRequest.parse("+f", parser: RigctldCommandParser())
    /// // request.extended == true, request.command == .getFrequency
    /// ```
    /// - Parameters:
    ///   - line: The command line without its terminator.
    ///   - parser: Parser for the command itself.
    /// - Returns: The request.
    /// - Throws: ``RigctldCommandParser/ParseError`` for malformed input.
    public static func parse(_ line: String, parser: RigctldCommandParser) throws -> RigctldRequest {
        var text = Substring(line.trimmingCharacters(in: .whitespacesAndNewlines))
        var extended = false
        var separator: Character = "\n"
        if let prefix = extendedPrefix(of: text) {
            extended = true
            separator = prefix == "+" ? "\n" : prefix
            text = text.dropFirst()
        }
        let command = try parser.parse(String(text))
        var tokens = text.split(whereSeparator: \.isWhitespace).map(String.init)
        // `w`'s one argument is the rest of the line (ARG_IN_LINE).
        if case .sendCommand(let line, nil) = command { tokens = [tokens.first ?? "", line] }
        let commandToken = tokens.isEmpty ? "" : tokens.removeFirst()
        var vfo: String?
        if let first = RigctldCommandParser.leadingVFO(commandToken: commandToken, args: tokens) {
            vfo = first
            tokens.removeFirst()
        }
        return RigctldRequest(command: command, extended: extended, separator: separator,
                              vfo: vfo, arguments: tokens)
    }

    /// The extended-response prefix that starts `text`, if any.
    ///
    /// rigctl_parse.c:1556-1590: `+` selects newline separation; any other
    /// punctuation except `\ _ # ( )` is the separator itself.
    static func extendedPrefix(of text: Substring) -> Character? {
        guard let first = text.first, first == "+" || first.isPunctuationPrefix else { return nil }
        return first
    }
}

private extension Character {
    /// Hamlib treats `ispunct(cmd)` other than `\ _ # ( )` as a separator prefix.
    var isPunctuationPrefix: Bool {
        guard isASCII, let scalar = unicodeScalars.first else { return false }
        let punct = (33...47).contains(scalar.value) || (58...64).contains(scalar.value)
            || (91...96).contains(scalar.value) || (123...126).contains(scalar.value)
        return punct && !"\\_#()".contains(self)
    }
}
