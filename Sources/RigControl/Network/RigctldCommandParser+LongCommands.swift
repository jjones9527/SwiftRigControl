import Foundation

// Long-form commands (`\set_freq 14074000`), moved out of
// RigctldCommandParser.swift to keep it under the 500-line cap.
// No behaviour change.

extension RigctldCommandParser {

    // MARK: - Long Command Parsing

    func parseLongCommand(_ input: String) throws -> RigctldCommand {
        let parts = input.split(maxSplits: 10, omittingEmptySubsequences: true,
                                whereSeparator: { $0 == " " || $0 == "\t" })  // rigctl scans args with whitespace-skipping scanf
        guard let commandName = parts.first else {
            throw ParseError.malformedCommand("Missing command name")
        }

        var args = parts.dropFirst().map(String.init)

        if let command = try parseReceiverSetting(String(commandName), args: args) { return command }

        if let command = try parseAntennaCommand(String(commandName), args: args) { return command }

        if let command = try parseSessionCommand(String(commandName), args: args) { return command }

        // Same VFO-strip logic as the short-form parser — real
        // Hamlib rigctld accepts `\set_ptt VFOA 1` etc. under
        // `vfo_opt=1`.
        if Self.longFormsAcceptingLeadingVFO.contains(String(commandName)) {
            let receive = Self.stripLeadingVFO(&args)
            if commandName == "set_split_vfo", let receive, receive != "VFOA" && receive != "Main" {
                throw ParseError.invalidParameter("unimplemented split receive VFO", value: receive)
            }
        }

        switch commandName {
        // Frequency control
        case "set_freq":
            guard let freqStr = args.first else {
                throw ParseError.missingParameter("frequency")
            }
            guard let freq = RigctldDecimal.parseFrequency(freqStr) else {
                throw ParseError.invalidParameter("frequency", value: freqStr)
            }
            return .setFrequency(hz: freq)

        case "get_freq":
            return .getFrequency

        // Mode control
        case "set_mode":
            guard let mode = args.first else {
                throw ParseError.missingParameter("mode")
            }
            let passband = args.count > 1 ? Int(args[1]) : nil
            return .setMode(mode: mode, passband: passband)

        case "get_mode":
            return .getMode

        // VFO control
        case "set_vfo":
            guard let vfo = args.first else {
                throw ParseError.missingParameter("vfo")
            }
            return .setVFO(vfo: vfo)

        case "get_vfo":
            return .getVFO

        // PTT control
        case "set_ptt":
            guard let pttStr = args.first else {
                throw ParseError.missingParameter("ptt")
            }
            guard let ptt = Int(pttStr) else {
                throw ParseError.invalidParameter("ptt", value: pttStr)
            }
            return .setPTT(enabled: ptt != 0)

        case "get_ptt":
            return .getPTT

        case "get_dcd":
            // Hamlib rigctl_parse.c:392 declares ARG_NOVFO.
            // Its netrigctl_get_dcd nevertheless appends VFOA when vfo_opt
            // is enabled (netrigctl.c:1393-1410). Accept that compatibility
            // token without silently treating a request for B as band A.
            guard args.isEmpty || args == ["VFOA"] else {
                throw ParseError.invalidParameter("get_dcd arguments", value: args.joined(separator: " "))
            }
            return .getDCD

        // Split control
        case "set_split_vfo":
            guard args.count >= 1 else {
                throw ParseError.missingParameter("split")
            }
            guard args.count <= 2 else { throw ParseError.malformedCommand("Unexpected split arguments") }
            guard let split = Int(args[0]) else {
                throw ParseError.invalidParameter("split", value: args[0])
            }
            let txVFO = args.count > 1 ? args[1] : nil
            return .setSplitVFO(enabled: split != 0, txVFO: txVFO)

        case "set_rit":
            return .setRIT(hz: try Self.parseOffset(args.first, name: "RIT"))

        case "get_rit":
            return .getRIT

        case "set_xit":
            return .setXIT(hz: try Self.parseOffset(args.first, name: "XIT"))

        case "get_xit":
            return .getXIT

        case "get_split_vfo":
            return .getSplitVFO

        case "set_split_freq":
            guard let freqStr = args.first else {
                throw ParseError.missingParameter("frequency")
            }
            guard let freq = RigctldDecimal.parseFrequency(freqStr) else {
                throw ParseError.invalidParameter("frequency", value: freqStr)
            }
            return .setSplitFrequency(hz: freq)

        case "get_split_freq":
            return .getSplitFrequency

        case "set_split_mode":
            guard let mode = args.first else {
                throw ParseError.missingParameter("mode")
            }
            let passband = args.count > 1 ? Int(args[1]) : nil
            return .setSplitMode(mode: mode, passband: passband)

        case "get_split_mode":
            return .getSplitMode

        // Power conversion
        case "power2mW":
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

        case "mW2power":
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
        case "set_level":
            guard args.count >= 2 else {
                throw ParseError.missingParameter("level name and value")
            }
            return .setLevel(name: args[0], value: args[1])

        case "get_level":
            guard let name = args.first else {
                throw ParseError.missingParameter("level name")
            }
            return .getLevel(name: name)

        // Information commands
        case "dump_caps":
            return .dumpCapabilities

        case "dump_state":
            return .dumpState

        case "chk_vfo":
            return .checkVFO

        // Per-connection VFO mode (rigctl_parse.c:404, rigctld.c:1286).
        case "set_vfo_opt":
            guard args.count == 1, let value = Int(args[0]) else {
                throw ParseError.invalidParameter("vfo option", value: args.joined(separator: " "))
            }
            return .setVFOOpt(value != 0)

        // Power state control
        case "set_powerstat":
            guard let onStr = args.first else {
                throw ParseError.missingParameter("power state")
            }
            guard let on = Int(onStr) else {
                throw ParseError.invalidParameter("power state", value: onStr)
            }
            return .setPowerStat(on: on != 0)

        case "get_powerstat":
            return .getPowerStat

        // Daemon-wide mode lock (rigctl_parse.c:6550-6606), ARG_NOVFO.
        case "set_lock_mode":
            guard let lockStr = args.first else {
                throw ParseError.missingParameter("lock mode")
            }
            guard args.count == 1, let lock = Int(lockStr) else {
                throw ParseError.invalidParameter("lock mode", value: args.joined(separator: " "))
            }
            return .setLockMode(lock)

        case "get_lock_mode":
            guard args.isEmpty else {
                throw ParseError.invalidParameter("get_lock_mode arguments", value: args.joined(separator: " "))
            }
            return .getLockMode

        // Protocol control
        case "set_ext_response":
            guard let enabledStr = args.first else {
                throw ParseError.missingParameter("enabled")
            }
            guard let enabled = Int(enabledStr) else {
                throw ParseError.invalidParameter("enabled", value: enabledStr)
            }
            return .setExtendedResponse(enabled: enabled != 0)

        case "quit", "q":
            return .quit

        // MARK: Phase 4.5 — function toggles, antenna, scan, CW

        case "set_func":
            guard args.count >= 2 else {
                throw ParseError.missingParameter("func name and value")
            }
            guard let v = Int(args[1]) else {
                throw ParseError.invalidParameter("func value", value: args[1])
            }
            return args[0].uppercased() == "DSQL" ? .setFuncValue(name: args[0], value: v) : .setFunc(name: args[0], enabled: v != 0)

        case "get_func":
            guard let name = args.first else {
                throw ParseError.missingParameter("func name")
            }
            return .getFunc(name: name)

        case "scan":
            if Self.leadingVFO(commandToken: "\\scan", args: args) != nil { args.removeFirst() }
            guard let fct = args.first else {
                throw ParseError.missingParameter("scan function")
            }
            let ch = args.count > 1 ? (Int(args[1]) ?? 0) : 0
            return .scan(function: fct, channel: ch)

        case "vfo_op":
            if Self.leadingVFO(commandToken: "\\vfo_op", args: args) != nil { args.removeFirst() }
            guard let op = args.first else {
                throw ParseError.missingParameter("vfo operation")
            }
            return .vfoOp(op: op)

        case "send_morse":
            // The args were tokenized on spaces; rejoin to recover
            // multi-word messages like "CQ CQ DE VA3ZTF".
            let text = args.joined(separator: " ")
            guard !text.isEmpty else {
                throw ParseError.missingParameter("morse text")
            }
            return .sendMorse(text: text)

        case "stop_morse":
            return .stopMorse

        default:
            throw ParseError.unknownCommand(String(commandName))
        }
    }
}
