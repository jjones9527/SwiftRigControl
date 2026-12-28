import Foundation

// MARK: - Replies with the wrong prefix (Hamlib `kenwood_transaction`)
//
// Hamlib ba5c3640c. When `kenwood_transaction` wants a reply, it checks that
// the reply starts with the command's first two characters (kenwood.c:680-681;
// `PS` is exempt). A reply that does not ("wrong reply", kenwood.c:688) is
// read past while `retry_read++ < rp->retry` (kenwood.c:694): the next frame is
// read without writing the command again (kenwood.c:703, "might be an async or
// corrupt reply"). When the retries run out the call fails with RIG_EPROTO
// (kenwood.c:707). That covers a late reply to an earlier command still on its
// way when the next one is written, which the per-operation flush cannot.
//
// The one-character error replies (`?`, `N`, `E`, `O`) are handled before the
// check (kenwood.c:566-670); they are passed to the caller, which maps them.
//
// `rp->retry` is the backend's `.retry`, per model (``wrongReplyRereads``).
// Divergence: Hamlib shares that counter with timeouts and bad terminators,
// which write the command again; here a timeout still throws, as before, so
// the counter counts wrong replies only.

/// A Kenwood-style text protocol that reads past replies whose prefix does not
/// match the query, as Hamlib's `kenwood_transaction` does.
///
/// Conformers set the expected prefix in `sendCommand` (``expectReply(to:)``)
/// and read query replies with ``readMatchingReply()``. Loops that already
/// skip unrelated frames (the `ID;` that verifies a set, unsolicited APRS
/// lines) read with ``readReplyFrame()`` and keep their own budgets.
protocol KenwoodReplyMatching: Actor {
    /// The prefix the next reply must carry; nil for no check.
    var expectedReplyPrefix: String? { get set }

    /// Wrong replies read past before giving up: the Hamlib backend's `.retry`.
    var wrongReplyRereads: Int { get }

    /// Reads one terminated reply, without the terminator, unchecked.
    func readReplyFrame() async throws -> String
}

extension KenwoodReplyMatching {
    /// Records the prefix `command`'s reply must carry; replaces any earlier one.
    func expectReply(to command: String) {
        expectedReplyPrefix = KenwoodReplyPrefix.expected(for: command)
    }

    /// Reads the reply to the last command sent, reading past up to
    /// ``wrongReplyRereads`` replies with another prefix.
    ///
    /// The expectation is consumed: a second read after the same command
    /// (a multi-frame reply) is unchecked.
    ///
    /// - Returns: The first reply with the expected prefix, or an error reply.
    /// - Throws: `RigError.invalidResponse` when every reply read had the
    ///   wrong prefix (Hamlib's RIG_EPROTO), or the read's own error.
    func readMatchingReply() async throws -> String {
        guard let prefix = expectedReplyPrefix else { return try await readReplyFrame() }
        expectedReplyPrefix = nil
        var rereads = 0
        while true {
            let reply = try await readReplyFrame()
            if KenwoodReplyPrefix.accepts(reply, expected: prefix) { return reply }
            guard rereads < wrongReplyRereads else { throw RigError.invalidResponse }
            rereads += 1
        }
    }
}

/// The prefix rule of `kenwood_transaction` (kenwood.c:680-681).
enum KenwoodReplyPrefix {
    /// Hamlib `.retry` for backends that do not set another value (most
    /// handheld, QRP Labs, (tr)uSDX and Hamgeek backends use 3).
    static let defaultRereads = 3

    /// The command's first two characters; nil for an empty command or `PS`,
    /// whose reply Hamlib does not check.
    static func expected(for command: String) -> String? {
        guard !command.isEmpty, command != "PS" else { return nil }
        return String(command.prefix(2))
    }

    /// Whether `reply` answers a command with prefix `expected`: an error
    /// reply, or a reply whose first one or two characters match.
    static func accepts(_ reply: String, expected: String) -> Bool {
        if isErrorReply(reply) { return true }
        return reply.hasPrefix(expected)
    }

    /// `?`, `N`, `E` or `O`: the replies kenwood.c:566-670 handles as errors.
    static func isErrorReply(_ reply: String) -> Bool {
        reply == "?" || reply == "N" || reply == "E" || reply == "O"
    }
}
