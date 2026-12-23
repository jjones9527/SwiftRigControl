import Foundation

// Information, combined-split and recognised-but-unsupported rigctld
// commands (completion-plan Milestone 2). Names from Hamlib's
// rigctl_parse.c `test_list`.

extension RigctldCommandParser {

    /// Short forms handled here, mapped to their long names.
    static let sessionShortForms: [Character: String] = [
        "_": "get_info", "1": "dump_caps", "K": "set_split_freq_mode", "k": "get_split_freq_mode",
        "A": "set_trn", "a": "get_trn",
        // set_bank is recognised and answered RPRT -11; raw passthrough is not exposed.
        "E": "set_mem", "e": "get_mem", "H": "set_channel", "h": "get_channel", "B": "set_bank",
        "P": "set_parm", "p": "get_parm", "w": "send_cmd", "W": "send_cmd_rx", "*": "reset", "3": "dump_conf",
    ]

    /// Hamlib commands this bridge recognises but does not implement.
    static let unsupportedHamlibCommands: Set<String> = [
        "set_bank",
        "set_conf", "get_conf", "dump_conf", "set_gpio", "get_gpio",
        "send_cmd", "send_cmd_rx", "send_raw", "send_dtmf", "recv_dtmf", "send_voice_mem",
        "stop_voice_mem", "wait_morse", "reset", "uplink", "halt", "pause", "test", "password",
        "set_password", "set_cache", "get_cache", "set_twiddle", "get_twiddle", "set_separator",
        "get_separator", "get_rig_info", "hamlib_version",
        "stream_caps", "stream_open", "stream_close", "stream_status", "stream_pause",
        "stream_resume", "stream_mute", "stream_unmute", "stream_metadata_read", "stream_drain",
        "stream_list",
    ]

    /// Parses a session/information command by long name, or returns nil.
    func parseSessionCommand(_ name: String, args rawArgs: [String]) throws -> RigctldCommand? {
        var args = rawArgs
        switch name {
        case "get_info":
            return .getInfo
        case "dump_caps":
            return .dumpCapabilities
        case "get_vfo_info":
            guard args.count == 1 else { throw ParseError.missingParameter("VFO") }
            return .getVFOInfo(vfo: args[0])
        case "get_vfo_list":
            return .getVFOList
        case "get_modes":
            return .getModes
        case "get_mode_bandwidths":
            // ARG_IN | ARG_NOVFO (rigctl_parse.c:470 at 814b01163).
            guard let mode = args.first else { throw ParseError.missingParameter("mode") }
            return .getModeBandwidths(mode: mode)
        case "set_split_freq_mode":
            // [VFO] TX-frequency TX-mode TX-passband (rigctl_parse.c:334).
            if args.count == 4, Self.vfoNames.contains(args[0]) { args.removeFirst() }
            guard args.count >= 2 else { throw ParseError.missingParameter("split frequency and mode") }
            guard let hz = RigctldDecimal.parseFrequency(args[0]) else {
                throw ParseError.invalidParameter("split frequency", value: args[0])
            }
            let passband = args.count > 2 ? Int(args[2]) : nil
            return .setSplitFreqMode(hz: hz, mode: args[1], passband: passband)
        case "get_split_freq_mode":
            if args.count == 1, Self.vfoNames.contains(args[0]) { args.removeFirst() }
            guard args.isEmpty else { throw ParseError.invalidParameter("arguments", value: args.joined(separator: " ")) }
            return .getSplitFreqMode
        case "set_parm":
            guard args.count >= 2 else { throw ParseError.missingParameter("parameter name and value") }
            return .setParm(name: args[0], value: args[1])
        case "get_parm":
            guard let parm = args.first else { throw ParseError.missingParameter("parameter name") }
            return .getParm(name: parm)
        case "set_mem":
            // sscanf("%d") in Hamlib; a non-number is a missing argument there.
            guard let first = args.first, let channel = Int(first) else {
                throw ParseError.missingParameter("memory channel")
            }
            return .setMem(channel: channel)
        case "get_mem":
            return .getMem
        case "set_channel":
            // rigctl_parse.c:4964: `H <channel|VFO>`, followed by one value per field.
            guard let target = args.first else { throw ParseError.missingParameter("channel") }
            return .setChannel(target: target, body: [])
        case "get_channel":
            // rigctl_parse.c:4970: `h <channel|VFO> <read_only>`, both sscanf'd.
            guard args.count >= 2, let readOnly = Int(args[1]) else {
                throw ParseError.missingParameter("channel and read-only flag")
            }
            return .getChannel(target: args[0], readOnly: readOnly)
        case "set_clock":
            guard let stamp = args.first else { throw ParseError.missingParameter("timestamp") }
            return .setClock(stamp)
        case "get_clock":
            return .getClock
        case "set_trn":
            return .transceive(set: true)
        case "get_trn":
            return .transceive(set: false)
        case "client_version":
            return .clientVersion(args.joined(separator: " "))
        default:
            return Self.unsupportedHamlibCommands.contains(name) ? .unsupported(name: name) : nil
        }
    }
}
