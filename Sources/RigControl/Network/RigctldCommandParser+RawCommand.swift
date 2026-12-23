import Foundation

// `w` / `\send_cmd` and `W` / `\send_cmd_rx` (rigctl_parse.c:434-435 at
// 814b01163). `w` is ARG_IN_LINE: its argument is the rest of the line,
// less one leading space (rigctl_parse.c:1864-1906). `W` is ARG_IN: two
// words, the command and a byte count or `\0xNN` terminator.
//
// Divergence: with no argument (or `W` with one) Hamlib reads the next line
// for it; the bridge answers RPRT -1, as for every missing argument.

extension RigctldCommandParser {

    func parseRawCommand(short input: String) throws -> RigctldCommand? {
        guard let first = input.first, first == "w" || first == "W" else { return nil }
        let rest = input.dropFirst()
        // `wx` is not a command; the short form needs whitespace or nothing next.
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
        return try rawCommand(receive: first == "W", rest: rest)
    }

    func parseRawCommand(long input: String) throws -> RigctldCommand? {
        let name = input.prefix(while: { $0 != " " && $0 != "\t" })
        guard name == "send_cmd" || name == "send_cmd_rx" else { return nil }
        return try rawCommand(receive: name == "send_cmd_rx", rest: input.dropFirst(name.count))
    }

    private func rawCommand(receive: Bool, rest: Substring) throws -> RigctldCommand {
        if receive {
            let words = rest.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard words.count >= 2 else { throw ParseError.missingParameter("command and reply length") }
            return .sendCommand(command: words[0], reply: words[1])
        }
        let line = rest.first == " " ? rest.dropFirst() : rest
        guard !line.isEmpty else { throw ParseError.missingParameter("command") }
        return .sendCommand(command: String(line), reply: nil)
    }
}
