import Foundation

/// Splits the lines that follow `H <channel>` into the channel's values the
/// way rigctld's `scanfc` reads them (rigctl_parse.c:657-685, 1236-1505 at
/// ba5c3640c): `fscanf` conversions over a stream, so values may share lines
/// or span several.
///
/// rigctld reads from a stream, so whatever follows the last value it read
/// stays there and is read as the next command. Its command reader takes one
/// character at a time and skips a leading space silently (a space is "not
/// found" and prints nothing, rigctl_parse.c:1806-1818), so
/// `14074000 USB 2400 f` sets the channel and then answers `f`.
/// ``remainder`` is that text, for the session to read as its next line.
///
/// The same holds after a value is refused (measured with `rigctld -m 1`
/// at ba5c3640c): a string conversion (`%127s` frequency, `%10s` mode) has
/// consumed its word, and an integer conversion (`%d`, `%ld`, `%lx`) has
/// consumed nothing (macOS libc pushes a lone sign back too), so
/// `H 0` + `f` answers `RPRT -1` and then the frequency, and `1f` takes
/// bank 1 before the antenna refuses `f`.
///
/// Divergence: rigctld reads that text one character at a time as commands;
/// the session reads it as one line, as it reads every line, so a remainder
/// such as `abc` is one (unknown) command here rather than three.
struct RigctldChannelBodyScanner {
    /// The unread part of the current line.
    private var pending: Substring = ""

    /// Whether the current line has no tokens left.
    var needsLine: Bool { pending.allSatisfy(\.isWhitespace) }

    /// Starts on the next received line. Only call when ``needsLine``.
    mutating func feed(_ line: String) {
        pending = Substring(line)
    }

    /// The next whitespace-separated word on the current line, or nil when
    /// it has none.
    mutating func nextToken() -> String? {
        nextString(maxLength: Int.max)
    }

    /// `%<maxLength>s`: skips whitespace, then takes at most `maxLength`
    /// non-whitespace characters; the rest of a longer word is left for the
    /// next conversion. Nil when the line has no word left.
    mutating func nextString(maxLength: Int) -> String? {
        let start = pending.drop(while: \.isWhitespace)
        guard !start.isEmpty else { return nil }
        let token = start.prefix(while: { !$0.isWhitespace }).prefix(maxLength)
        pending = start[token.endIndex...]
        return String(token)
    }

    /// `%d` / `%ld` (or `%lx` when `hex`): skips whitespace, then takes the
    /// longest sign-and-digits prefix, leaving whatever follows (`1f` gives
    /// `1` and leaves `f`). When no digit follows, nothing but the whitespace
    /// is consumed and the result is nil. A `%lx` value may carry `0x`; the
    /// result is the digits without it.
    mutating func nextInteger(hex: Bool) -> String? {
        let start = pending.drop(while: \.isWhitespace)
        var cursor = start.startIndex
        var sign = ""
        if cursor < start.endIndex, start[cursor] == "+" || start[cursor] == "-" {
            sign = start[cursor] == "-" ? "-" : ""
            cursor = start.index(after: cursor)
        }
        let isDigit: (Character) -> Bool = { hex ? $0.isHexDigit : ($0.isASCII && $0.isNumber) }
        if hex, start[cursor...].hasPrefix("0x") || start[cursor...].hasPrefix("0X") {
            let afterPrefix = start.index(cursor, offsetBy: 2)
            if afterPrefix < start.endIndex, isDigit(start[afterPrefix]) { cursor = afterPrefix }
        }
        let digits = start[cursor...].prefix(while: isDigit)
        guard !digits.isEmpty else {
            pending = start
            return nil
        }
        pending = start[digits.endIndex...]
        return sign + digits
    }

    /// The rest of the current line without its leading whitespace, or nil
    /// when nothing but whitespace is left.
    var remainder: String? {
        let rest = pending.drop(while: \.isWhitespace)
        return rest.isEmpty ? nil : String(rest)
    }
}
