import Foundation

// Leading-VFO recognition shared by the parser and RigctldRequest. Moved
// out of RigctldCommandParser.swift to keep that file near the size cap.

extension RigctldCommandParser {

    /// Commands whose leading VFO is recognised by arity: `G`/`vfo_op`
    /// (one argument) and `g`/`scan` (two). Hamlib accepts a VFO on both
    /// (rigctl_parse.c:346-347), but `MEM` is also a scan function, so a
    /// token is a VFO only when the command's own arguments follow it.
    ///
    /// `R`/`set_rptr_shift` is checked the same way: `None` is both a VFO
    /// name and the simplex shift (`rig_parse_rptr_shift`, misc.c:1821-1837).
    /// Bench 2026-12-30 on the ID-51: `R None` answered RPRT -1 because
    /// `None` was taken as the VFO; `R VFOB None` worked.
    static let arityCheckedVFOCommands: [String: Int] = [
        "G": 1, "vfo_op": 1, "g": 2, "scan": 2, "R": 1, "set_rptr_shift": 1,
    ]

    /// The leading VFO token of `args`, if the command takes one there.
    static func leadingVFO(commandToken token: String, args: [String]) -> String? {
        guard let first = args.first, vfoNames.contains(first) else { return nil }
        let key = token.hasPrefix("\\") ? String(token.dropFirst()) : token
        if let arity = arityCheckedVFOCommands[key] {
            return args.count > arity ? first : nil
        }
        return acceptsLeadingVFO(commandToken: token) ? first : nil
    }

    /// Whether a command token (`f`, `\\get_freq`) takes a leading VFO
    /// argument in VFO mode, i.e. its Hamlib entry lacks `ARG_NOVFO`.
    static func acceptsLeadingVFO(commandToken token: String) -> Bool {
        if token.hasPrefix("\\") {
            let name = String(token.dropFirst())
            return longFormsAcceptingLeadingVFO.contains(name) || receiverSettingNames.contains(name)
        }
        guard token.count == 1, let char = token.first else { return false }
        return shortFormsAcceptingLeadingVFO.contains(char) || "NnRrOoCcDd".contains(char)
    }

    /// Receiver-setting commands, which take a VFO in Hamlib but parse it
    /// themselves (RigctldCommandParser+ReceiverSettings).
    private static let receiverSettingNames: Set<String> = [
        "set_ts", "get_ts", "set_rptr_shift", "get_rptr_shift", "set_rptr_offs", "get_rptr_offs",
        "set_ctcss_tone", "get_ctcss_tone", "set_dcs_code", "get_dcs_code",
        "set_ctcss_sql", "get_ctcss_sql", "set_dcs_sql", "get_dcs_sql",
    ]
}
