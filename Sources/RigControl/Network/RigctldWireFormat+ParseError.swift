import Foundation

// MARK: - Reply to a line that does not parse
//
// Hamlib rigctld prints the extended-response header (`name:[ VFO][ args]<sep>`)
// before it runs the command's action (rigctl_parse.c:2680-2723 at 814b01163),
// and an argument that does not scan fails inside the action (`CHKSCN1ARG`,
// rigctl_parse.c:233). So `+F abc` answers `set_freq: abc\nRPRT -1\n` and
// `;F abc` answers `set_freq: abc;RPRT -1\n`. Before v1.6.0 the bridge answered
// a bare `RPRT -1\n` in both cases, which a client reading the extended
// framing takes as a missing header.
//
// Kept deliberately different (HAMLIB_BRIDGE_CONNECTION_2026-12-06): Hamlib
// answers nothing at all for an unknown command and waits for more input when
// an argument is missing; the bridge answers `RPRT -1` so a client is never
// left waiting. Those replies keep no header, since Hamlib prints none.

extension RigctldCommandParser {

    /// Hamlib's single-character commands and their long names
    /// (`test_list`, rigctl_parse.c:375-470 at 814b01163).
    static let hamlibShortForms: [Character: String] = [
        "F": "set_freq", "f": "get_freq", "M": "set_mode", "m": "get_mode",
        "I": "set_split_freq", "i": "get_split_freq", "X": "set_split_mode", "x": "get_split_mode",
        "K": "set_split_freq_mode", "k": "get_split_freq_mode", "S": "set_split_vfo", "s": "get_split_vfo",
        "N": "set_ts", "n": "get_ts", "L": "set_level", "l": "get_level", "U": "set_func", "u": "get_func",
        "P": "set_parm", "p": "get_parm", "G": "vfo_op", "g": "scan", "A": "set_trn", "a": "get_trn",
        "R": "set_rptr_shift", "r": "get_rptr_shift", "O": "set_rptr_offs", "o": "get_rptr_offs",
        "C": "set_ctcss_tone", "c": "get_ctcss_tone", "D": "set_dcs_code", "d": "get_dcs_code",
        "V": "set_vfo", "v": "get_vfo", "T": "set_ptt", "t": "get_ptt", "E": "set_mem", "e": "get_mem",
        "H": "set_channel", "h": "get_channel", "B": "set_bank", "_": "get_info",
        "J": "set_rit", "j": "get_rit", "Z": "set_xit", "z": "get_xit", "Y": "set_ant", "y": "get_ant",
        "w": "send_cmd", "W": "send_cmd_rx", "*": "reset", "b": "send_morse",
        "2": "power2mW", "4": "mW2power", "1": "dump_caps", "3": "dump_conf",
    ]

    /// Every long name in Hamlib's `test_list` (rigctl_parse.c:375-490 at 814b01163).
    static let hamlibCommandNames: Set<String> = Set(hamlibShortForms.values).union([
        "chk_vfo", "client_version", "dump_state", "get_cache", "get_clock", "get_conf",
        "get_ctcss_sql", "get_dcd", "get_dcs_sql", "get_gpio", "get_lock_mode",
        "get_mode_bandwidths", "get_modes", "get_powerstat", "get_rig_info", "get_separator",
        "get_twiddle", "get_vfo_info", "get_vfo_list", "halt", "hamlib_version", "password",
        "pause", "recv_dtmf", "send_dtmf", "send_raw", "send_voice_mem", "set_cache",
        "set_clock", "set_conf", "set_ctcss_sql", "set_dcs_sql", "set_gpio", "set_lock_mode",
        "set_powerstat", "set_separator", "set_twiddle", "set_vfo_opt", "stop_morse",
        "stop_voice_mem", "stream_caps", "stream_close", "stream_drain", "stream_list",
        "stream_metadata_read", "stream_mute", "stream_open", "stream_pause", "stream_resume",
        "stream_status", "stream_unmute", "test", "uplink", "wait_morse",
    ])

    /// Hamlib `CMD_SENSITIVE` commands: the header carries no arguments
    /// (rigctl_parse.c:2693-2698).
    static let sensitiveCommandNames: Set<String> = ["password"]
}

extension RigctldWireFormat {

    /// The reply to `line` when it does not parse: `RPRT -1`, after Hamlib's
    /// extended header when the line asked for extended framing and names a
    /// Hamlib command.
    ///
    /// - Parameters:
    ///   - line: The request line, without its terminator.
    ///   - sessionExtended: The connection is in `\set_ext_response 1` mode.
    ///   - vfoMode: The connection's `vfo_opt`.
    /// - Returns: The wire reply.
    static func parseErrorReply(for line: String, sessionExtended: Bool, vfoMode: Bool) -> String {
        let response = RigctldResponse.error(.invalidParam)
        guard let request = failedRequest(line, sessionExtended: sessionExtended) else {
            return response.formatDefault()
        }
        return format(response, request: request, vfoMode: vfoMode)
    }

    /// What Hamlib would echo in the header for a line that did not parse,
    /// or nil when the reply has no header.
    static func failedRequest(_ line: String, sessionExtended: Bool) -> RigctldRequest? {
        var text = Substring(line.trimmingCharacters(in: .whitespacesAndNewlines))
        var extended = sessionExtended
        var separator: Character = "\n"
        if let prefix = RigctldRequest.extendedPrefix(of: text) {
            extended = true
            separator = prefix == "+" ? "\n" : prefix
            text = text.dropFirst()
        }
        guard extended else { return nil }
        var tokens = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return nil }
        let token = tokens.removeFirst()
        let name: String
        if token.hasPrefix("\\") {
            name = String(token.dropFirst())
            guard RigctldCommandParser.hamlibCommandNames.contains(name) else { return nil }
        } else if token.count == 1, let char = token.first, let short = RigctldCommandParser.hamlibShortForms[char] {
            name = short
        } else {
            return nil
        }
        var vfo: String?
        if let first = RigctldCommandParser.leadingVFO(commandToken: token, args: tokens) {
            vfo = first
            tokens.removeFirst()
        }
        if RigctldCommandParser.sensitiveCommandNames.contains(name) { tokens = [] }
        return RigctldRequest(command: .unsupported(name: name), extended: true, separator: separator,
                              vfo: vfo, arguments: tokens)
    }
}
