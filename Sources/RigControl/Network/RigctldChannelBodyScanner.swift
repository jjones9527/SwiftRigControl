import Foundation

/// Splits the lines that follow `H <channel>` into the channel's values the
/// way rigctld's `scanfc` reads them (rigctl_parse.c:657-685, 1236-1505 at
/// ba5c3640c): whitespace-separated tokens that may share lines or span
/// several.
///
/// rigctld reads from a stream, so whatever follows the last value on its
/// line stays there and is read as the next command. Its command reader
/// takes one character at a time and skips a leading space silently (a
/// space is "not found" and prints nothing, rigctl_parse.c:1806-1818), so
/// `14074000 USB 2400 f` sets the channel and then answers `f`.
/// ``remainder`` is that text, for the session to read as its next line.
struct RigctldChannelBodyScanner {
    /// The unread part of the current line.
    private var pending: Substring = ""

    /// Whether the current line has no tokens left.
    var needsLine: Bool { pending.allSatisfy(\.isWhitespace) }

    /// Starts on the next received line. Only call when ``needsLine``.
    mutating func feed(_ line: String) {
        pending = Substring(line)
    }

    /// The next token on the current line, or nil when it has none.
    mutating func nextToken() -> String? {
        let start = pending.drop(while: \.isWhitespace)
        guard !start.isEmpty else { return nil }
        let token = start.prefix(while: { !$0.isWhitespace })
        pending = start[token.endIndex...]
        return String(token)
    }

    /// The rest of the current line without its leading whitespace, or nil
    /// when nothing but whitespace is left.
    var remainder: String? {
        let rest = pending.drop(while: \.isWhitespace)
        return rest.isEmpty ? nil : String(rest)
    }
}
