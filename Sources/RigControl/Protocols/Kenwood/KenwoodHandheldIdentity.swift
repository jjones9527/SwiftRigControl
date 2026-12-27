import Foundation

// MARK: - `ID` probe at connect (Hamlib `kenwood_open`)
//
// Hamlib ba5c3640c. Which TH/TM backends open with `kenwood_open`:
//
//   TH-D74, TH-D75     `kenwood_open` (thd74.c:2816, 2998)         sends `ID`
//   TM-V71(A)          `kenwood_open` (tmd710.c:520)               sends `ID`
//   TH-F6A, TH-F7E     `thf6a_open` / `thf7e_open` return
//                      `kenwood_open` (thf6a.c:284-287, thf7.c:278-281)  sends `ID`
//   TH-D72, TH-D72A    `thd72_open` (thd72.c:149-160): `BC 0` only  no `ID`
//   TM-D710(G)         `tmd710_open` (tmd710.c:657-676): `BC`, `VM`, `BC`  no `ID`
//
// `kenwood_open` (kenwood.c:1519-1783) sends `ID` (retried once after 200 ms,
// kenwood.c:1541-1548) and strips `ID` and one space from the reply
// (kenwood.c:1688-1694: `ID TH-F6` is `TH-F6`). Then:
//
//   - A reply that matches no entry of `kenwood_id_string_list`
//     (kenwood.c:132-137 for these radios: `TH-D74`, `TH-D75`, `TM-V71`,
//     `TH-F6`, `TH-F7`), or matches another model, is not fatal: "your rig
//     did not match but we will continue anyways" (kenwood.c:1774-1782).
//   - No answer (timeout) makes it try `FA` (kenwood.c:1631-1652), which these
//     radios do not have, so the open fails; any other error fails it at once
//     (kenwood.c:1653-1660).
//   - On a match for the right model it also reads `AI` and turns it off if
//     on, and (not for the TH-D74/D75) reads `IF` for split. The `AI` part
//     follows the probe (`KenwoodAutoInformation.swift`); `IF` is not sent.
//
// We send one `ID` before the connect-time `BC` exchange and keep the outcome
// (`identityAtConnect` on each actor). A wrong radio does not fail the
// connect, as in Hamlib. Divergences, both keeping the lenient connect these
// actors already have (``ReadsVFOAtConnect``): no 200 ms retry (it is for a
// TS-450S that drops the first `ID`); and where Hamlib's open fails, we
// connect anyway. No answer ends the connect-time exchange with band A
// assumed (the `BC` read that follows would time out too); an error reply is
// recorded and the `BC` exchange still runs.
//
// The TH-D72 and TM-D710 send no `ID`, as in Hamlib. A wrong-radio guard for
// them would add a command Hamlib does not send, and with Hamlib's
// "continue anyways" it could not fail the connect.

/// What a connect-time `ID` probe got back.
enum KenwoodIdentityProbe: Equatable, Sendable {
    /// The radio did not answer (the connect-time exchange stops here).
    case noAnswer
    /// The radio answered with something other than an `ID` reply (`?`, `N`).
    case refused
    /// The model named in the reply: `TH-F6` for `ID TH-F6`, `` for a bare
    /// `ID` (the TH-D72's TNC echo).
    case identified(String)

    /// Sends `ID` and reads one reply with the actor's own wire helpers.
    ///
    /// - Parameters:
    ///   - isolation: The calling actor, whose helpers the closures use.
    ///   - send: Writes a command with the actor's terminator.
    ///   - receive: Reads one reply without its terminator.
    /// - Returns: The outcome; this never throws, as the probe cannot fail a connect.
    static func probe(
        isolation: isolated (any Actor)? = #isolation,
        send: (String) async throws -> Void,
        receive: () async throws -> String
    ) async -> KenwoodIdentityProbe {
        do {
            try await send("ID")
            return parse(try await receive())
        } catch {
            return .noAnswer
        }
    }

    /// Parses an `ID` reply as `kenwood_open` does (kenwood.c:1688-1694).
    ///
    /// - Parameter reply: The reply without its terminator.
    /// - Returns: `.identified` for a reply starting `ID`, else `.refused`.
    static func parse(_ reply: String) -> KenwoodIdentityProbe {
        guard reply.hasPrefix("ID") else { return .refused }
        var model = reply.dropFirst(2)
        if model.first == " " { model = model.dropFirst() }
        return .identified(String(model))
    }
}
