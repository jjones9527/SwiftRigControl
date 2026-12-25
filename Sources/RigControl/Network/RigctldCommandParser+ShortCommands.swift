import Foundation

// Short-form commands (`F 14074000`), moved out of
// RigctldCommandParser.swift to keep it under the 500-line cap.
// No behaviour change.

extension RigctldCommandParser {

    // MARK: - Short Command Parsing

    func parseShortCommand(_ input: String) throws -> RigctldCommand {
        let parts = input.split(maxSplits: 10, omittingEmptySubsequences: true,
                                whereSeparator: { $0 == " " || $0 == "\t" })  // rigctl scans args with whitespace-skipping scanf
        guard let commandChar = parts.first, commandChar.count == 1 else {
            throw ParseError.unknownCommand(input)
        }

        guard let char = commandChar.first else {
            throw ParseError.unknownCommand(input)
        }
        var args = parts.dropFirst().map(String.init)

        if let name = Self.sessionShortForms[char],
           let command = try parseSessionCommand(name, args: args) {
            return command
        }

        let receiverShortForms: [Character: String] = [
            "N": "set_ts", "n": "get_ts", "R": "set_rptr_shift", "r": "get_rptr_shift",
            "O": "set_rptr_offs", "o": "get_rptr_offs", "C": "set_ctcss_tone", "c": "get_ctcss_tone",
            "D": "set_dcs_code", "d": "get_dcs_code",
        ]
        if let name = receiverShortForms[char], let command = try parseReceiverSetting(name, args: args) {
            return command
        }

        if char == "Y" || char == "y",
           let command = try parseAntennaCommand(char == "Y" ? "set_ant" : "get_ant", args: args) { return command }

        // Strip a leading canonical VFO name for every command whose
        // Hamlib table entry does NOT set `ARG_NOVFO`
        // (`tests/rigctl_parse.c` command table, lines ~287-352).
        // Clients running `vfo_opt=1` prefix these; netrigctl auto-
        // enables `vfo_opt` when the server's `\dump_state`
        // advertises multiple VFOs, which SwiftRigControl does for
        // any `hasVFOB: true` radio. Not stripping here throws
        // `-1 Invalid parameter` back at the client
        // (macwinlink-releases#54).
        //
        // Excluded (ARG_NOVFO in Hamlib):
        //   V/v (VFO is the semantic arg), b (send_morse), g (scan),
        //   G (vfo_op), and no short forms exist for the
        //   dump_*/set_powerstat/power2mW/mW2power family.
        if Self.shortFormsAcceptingLeadingVFO.contains(char) {
            let receive = Self.stripLeadingVFO(&args)
            if char == "S", let receive, receive != "VFOA" && receive != "Main" {
                throw ParseError.invalidParameter("unimplemented split receive VFO", value: receive)
            }
        }

        switch char {
        // Frequency control
        case "F":
            guard let freqStr = args.first else {
                throw ParseError.missingParameter("frequency")
            }
            guard let freq = RigctldDecimal.parseFrequency(freqStr) else {
                throw ParseError.invalidParameter("frequency", value: freqStr)
            }
            return .setFrequency(hz: freq)

        case "f":
            return .getFrequency

        // Mode control
        case "M":
            guard let mode = args.first else {
                throw ParseError.missingParameter("mode")
            }
            let passband = args.count > 1 ? Int(args[1]) : nil
            return .setMode(mode: mode, passband: passband)

        case "m":
            return .getMode

        // VFO control
        case "V":
            guard let vfo = args.first else {
                throw ParseError.missingParameter("vfo")
            }
            return .setVFO(vfo: vfo)

        case "v":
            return .getVFO

        // PTT control
        case "T":
            guard let pttStr = args.first else {
                throw ParseError.missingParameter("ptt")
            }
            guard let ptt = Int(pttStr) else {
                throw ParseError.invalidParameter("ptt", value: pttStr)
            }
            return .setPTT(enabled: ptt != 0)

        case "t":
            return .getPTT

        // Split control
        case "S":
            guard args.count >= 1 else {
                throw ParseError.missingParameter("split")
            }
            guard args.count <= 2 else { throw ParseError.malformedCommand("Unexpected split arguments") }
            guard let split = Int(args[0]) else {
                throw ParseError.invalidParameter("split", value: args[0])
            }
            let txVFO = args.count > 1 ? args[1] : nil
            return .setSplitVFO(enabled: split != 0, txVFO: txVFO)

        case "s":
            return .getSplitVFO

        // RIT / XIT (Hamlib `set_rit` / `set_xit`: signed Hz, 0 resets)
        case "J":
            return .setRIT(hz: try Self.parseOffset(args.first, name: "RIT"))

        case "j":
            return .getRIT

        case "Z":
            return .setXIT(hz: try Self.parseOffset(args.first, name: "XIT"))

        case "z":
            return .getXIT

        case "I":
            guard let freqStr = args.first else {
                throw ParseError.missingParameter("frequency")
            }
            guard let freq = RigctldDecimal.parseFrequency(freqStr) else {
                throw ParseError.invalidParameter("frequency", value: freqStr)
            }
            return .setSplitFrequency(hz: freq)

        case "i":
            return .getSplitFrequency

        case "X":
            guard let mode = args.first else {
                throw ParseError.missingParameter("mode")
            }
            let passband = args.count > 1 ? Int(args[1]) : nil
            return .setSplitMode(mode: mode, passband: passband)

        case "x":
            return .getSplitMode

        // Power conversion
        case "2":
            guard args.count >= 3 else {
                throw ParseError.missingParameter("power, frequency, mode")
            }
            // Hamlib `rig_power2mW` (src/rig.c) rejects power outside
            // 0.0...1.0 with -RIG_EINVAL; mirror that rather than clamp.
            guard let power = RigctldDecimal.parseDouble(args[0]),
                  (0.0...1.0).contains(power) else {
                throw ParseError.invalidParameter("power", value: args[0])
            }
            guard let freq = RigctldDecimal.parseFrequency(args[1]) else {
                throw ParseError.invalidParameter("frequency", value: args[1])
            }
            return .power2mW(power: power, frequency: freq, mode: args[2])

        case "4":
            guard args.count >= 3 else {
                throw ParseError.missingParameter("power, frequency, mode")
            }
            guard let powerMW = Int(args[0]) else {
                throw ParseError.invalidParameter("power", value: args[0])
            }
            guard let freq = RigctldDecimal.parseFrequency(args[1]) else {
                throw ParseError.invalidParameter("frequency", value: args[1])
            }
            return .mW2power(powerMW: powerMW, frequency: freq, mode: args[2])

        // Level commands
        case "L":
            guard args.count >= 2 else {
                throw ParseError.missingParameter("level name and value")
            }
            return .setLevel(name: args[0], value: args[1])

        case "l":
            guard let name = args.first else {
                throw ParseError.missingParameter("level name")
            }
            return .getLevel(name: name)

        // Quit. `Q` is reserved for quit alongside `q` (rigctl_parse.c:317, 1671).
        case "q", "Q":
            return .quit

        // Function toggles (Phase 4.5) — Hamlib `U`/`u` short forms
        case "U":
            guard args.count >= 2 else {
                throw ParseError.missingParameter("func name and value")
            }
            guard let v = Int(args[1]) else {
                throw ParseError.invalidParameter("func value", value: args[1])
            }
            return args[0].uppercased() == "DSQL" ? .setFuncValue(name: args[0], value: v) : .setFunc(name: args[0], enabled: v != 0)

        case "u":
            guard let name = args.first else {
                throw ParseError.missingParameter("func name")
            }
            return .getFunc(name: name)

        // Antenna (Phase 4.5) — Hamlib `Y`/`y` short forms
        // Scanning (Phase 4.5) — Hamlib `g` short form
        case "g":
            if Self.leadingVFO(commandToken: "g", args: args) != nil { args.removeFirst() }
            guard let fct = args.first else {
                throw ParseError.missingParameter("scan function")
            }
            let ch = args.count > 1 ? (Int(args[1]) ?? 0) : 0
            return .scan(function: fct, channel: ch)

        // VFO operation (v1.1) — Hamlib `G` short form
        case "G":
            if Self.leadingVFO(commandToken: "G", args: args) != nil { args.removeFirst() }
            guard let op = args.first else {
                throw ParseError.missingParameter("vfo operation")
            }
            return .vfoOp(op: op)

        // CW send (Phase 4.5) — Hamlib `b` short form takes
        // free-form text. Join all remaining args back with spaces
        // so multi-word messages survive the tokenizer.
        case "b":
            let text = args.joined(separator: " ")
            guard !text.isEmpty else {
                throw ParseError.missingParameter("morse text")
            }
            return .sendMorse(text: text)

        default:
            throw ParseError.unknownCommand(String(char))
        }
    }
}
