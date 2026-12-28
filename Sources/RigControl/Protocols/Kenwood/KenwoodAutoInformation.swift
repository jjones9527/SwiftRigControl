import Foundation

// MARK: - `AI` (auto-information) at open and close, per Hamlib
//
// Hamlib ba5c3640c. `kenwood_open` (kenwood.c:1519-1783) sends `ID`; when the
// reply names an entry of `kenwood_id_string_list` (kenwood.c:101-137) whose
// model is the open driver's own (kenwood.c:1715), it:
//
//   1. reads the `AI` state, `kenwood_get_trn` (kenwood.c:5946-5988): the HF
//      reply must be 3 characters (`AIn`), the TH-D7A/D74/D75 and TM-D700 reply
//      4 (`AI n`); TS-450S, TS-690S, TS-790, TS-850, TS-950S/SDX, PowerSDR and
//      Thetis have no `AI` read (kenwood.c:5958-5963); PT8000A skips it;
//   2. turns `AI` off unless it read off (kenwood.c:1727-1733). A failed or
//      missing read leaves the state unknown (-1), which is "not off", so `AI0`
//      is sent. `kenwood_set_trn` (kenwood.c:5914-5942): `AI0` (verified with
//      `ID`), `AI 0` with a reply read on the TH-D7A/D74/D75;
//   3. reads `IF` for split (all but TH-D74/D75/D7A, TM-D700).
//
// `kenwood_close` (kenwood.c:1786-1806) writes the state read at open back
// (`AI1`, TS-990S `AI2`, or `AI0`), only when it was read (trn_state >= 0) and
// `priv->poweron` is set. That flag is set only in kenwood_open's `PS` branch
// (kenwood.c:1551-1572), which needs an `ID` answer and `has_ps`; `has_ps` is
// 0 for the TS-450S, TS-50, TS-140S, TS-2000, TS-440, TS-790 and QRP Labs
// (kenwood.c:1424-1435). Backends with no `.rig_close` restore nothing.
//
// `flexradio_open` (flex.c:115-158) accepts any `ID` reply, reads `AI` and sends
// `AI0` whatever it read; it never sets `poweron`, so nothing is restored.
// `pihpsdr_open` (pihpsdr.c:1352-1373) needs `ID019` and sends `AI0` without a
// read.
//
// What we do not send: kenwood_open's `PS` (power) and `FV` (TS-590S/990S
// firmware) reads, its `IF` reads (get_vfo and split; we read split on
// demand), and `ts450_open`'s `TO` probe. They fill Hamlib state we do not keep.

/// How a Kenwood-protocol radio's connect and disconnect handle `AI`, taken
/// from the Hamlib backend's open and close (see the file comment).
struct KenwoodAutoInformationPolicy: Sendable, Equatable {

    /// Which `ID` reply counts as this radio.
    enum Identity: Sendable, Equatable {
        /// No `ID` is sent; an unverified `AI0` is sent at connect, as through
        /// v1.6.0 (a ``KenwoodProtocol`` made with its public initializer).
        case notProbed
        /// The `kenwood_id_string_list` body, `024` for `ID024`.
        case model(String)
        /// Any `ID` reply (`flexradio_open`).
        case anyReply
        /// The backend's model is not in `kenwood_id_string_list`, so Hamlib
        /// never matches it (TX-500, SDR Console, QRP Labs QCX/QDX).
        case unlisted
    }

    /// When `AI0` is sent after a matching `ID`.
    enum TurnOff: Sendable, Equatable {
        /// Unless the read answered off (kenwood_open).
        case unlessReadOff
        /// Whatever was read (`flexradio_open`, `pihpsdr_open`).
        case always
        /// Never: the radio has no `AI` command (PowerSDR, Thetis).
        case never
    }

    var identity: Identity
    /// Whether `AI` is read before it is turned off.
    var readsState: Bool
    var turnOff: TurnOff
    /// The command that puts `AI` back on at disconnect, nil when the backend
    /// restores nothing. Off is restored with `AI0`.
    var restoreOnCommand: String?

    /// kenwood_open with an `AI` read; `restoreOn` nil without kenwood_close
    /// or without `poweron`.
    static func kenwoodOpen(id: String, restoreOn: String?) -> Self {
        Self(identity: .model(id), readsState: true, turnOff: .unlessReadOff, restoreOnCommand: restoreOn)
    }

    /// kenwood_open for a model with no `AI` read: `AI0` always, nothing restored.
    static func kenwoodOpenWithoutRead(id: String) -> Self {
        Self(identity: .model(id), readsState: false, turnOff: .unlessReadOff, restoreOnCommand: nil)
    }

    /// The public initializer's policy: an unverified `AI0` at connect, no `ID`.
    static let offAtConnect = Self(identity: .notProbed, readsState: false, turnOff: .always, restoreOnCommand: nil)

    /// TX-500, SDR Console, QCX/QDX: Hamlib's `ID` never matches the driver.
    static let unlisted = Self(identity: .unlisted, readsState: false, turnOff: .always, restoreOnCommand: nil)

    /// QRP Labs QMX: `kenwood_open` sends `ID`, which answers as a TS-480, so
    /// `AI` is left alone there; `qrplabs_qmx_open` then sends `AI0` itself,
    /// verified with `ID` (qmx.c:477-481). ``QRPLabsQMXProtocol`` sends it.
    static let qmx = Self(identity: .unlisted, readsState: false, turnOff: .never, restoreOnCommand: nil)

    /// `flexradio_open` for the Flex 6000 (CAT port).
    static let flex6000 = Self(identity: .anyReply, readsState: true, turnOff: .always, restoreOnCommand: nil)

    /// `flexradio_open` for PowerSDR and Thetis: `kenwood_set_trn` and
    /// `kenwood_get_trn` refuse them (kenwood.c:5920-5923, 5958-5963).
    static let powerSDR = Self(identity: .anyReply, readsState: false, turnOff: .never, restoreOnCommand: nil)

    /// `pihpsdr_open`: `ID019`, then `AI0`.
    static let piHPSDR = Self(identity: .model("019"), readsState: false, turnOff: .always, restoreOnCommand: nil)

    /// Whether an `ID` probe outcome names this radio.
    func matches(_ probe: KenwoodIdentityProbe) -> Bool {
        guard case .identified(let body) = probe else { return false }
        switch identity {
        case .model(let id): return body == id
        case .anyReply: return true
        case .notProbed, .unlisted: return false
        }
    }
}

/// Parsing and the handheld exchange for `AI` (see the file comment).
enum KenwoodAutoInformation {

    /// The state in a 3-character `AIn` reply (`kenwood_get_trn`, HF form):
    /// true for on, false for `AI0`, nil for any other reply.
    static func state(fromHFReply reply: String) -> Bool? {
        let characters = Array(reply)
        guard characters.count == 3, reply.hasPrefix("AI") else { return nil }
        return characters[2] != "0"
    }

    /// The state in a 4-character `AI n` reply (TH-D7A/D74/D75, TM-D700 form).
    static func state(fromSpacedReply reply: String) -> Bool? {
        let characters = Array(reply)
        guard characters.count == 4, reply.hasPrefix("AI") else { return nil }
        return characters[3] != "0"
    }

    /// How a handheld's Hamlib open writes `AI`.
    enum HandheldSyntax: Sendable {
        /// TH-D74/D75: `AI` answers `AI n`; off is `AI 0`, whose reply is read.
        case spaced
        /// TM-V71, TH-F6A/F7E: kenwood_get_trn's HF branch. The 3-character
        /// check rejects these radios' `AI n` reply (to be confirmed on a
        /// radio), so the state stays unknown and `AI0` (no space) is sent,
        /// verified with `ID`. We send what Hamlib sends.
        case hfForm
    }

    /// Reads `AI` and turns it off after a matching `ID`, as `kenwood_open`.
    ///
    /// - Parameters:
    ///   - syntax: The radio's form.
    ///   - restores: Whether the backend's close writes the state back.
    ///   - isolation: The calling actor.
    ///   - send: Writes a command with the actor's terminator.
    ///   - receive: Reads one reply without its terminator.
    /// - Returns: The command disconnect sends, or nil. Never throws: Hamlib
    ///   ignores every error here.
    static func openHandheld(
        _ syntax: HandheldSyntax,
        restores: Bool,
        isolation: isolated (any Actor)? = #isolation,
        send: (String) async throws -> Void,
        receive: () async throws -> String
    ) async -> String? {
        var state: Bool?
        do {
            try await send("AI")
            let reply = try await receive()
            state = syntax == .spaced ? Self.state(fromSpacedReply: reply) : Self.state(fromHFReply: reply)
        } catch {
            state = nil
        }
        if state != false {
            await writeHandheld(on: false, syntax, send: send, receive: receive)
        }
        guard restores, let state else { return nil }
        return state ? "AI1" : "AI0"
    }

    /// Writes `AI` in the handheld's form and reads what Hamlib reads.
    ///
    /// - Parameters:
    ///   - on: The state to write.
    ///   - syntax: The radio's form.
    ///   - isolation: The calling actor.
    ///   - send: Writes a command with the actor's terminator.
    ///   - receive: Reads one reply without its terminator.
    static func writeHandheld(
        on: Bool,
        _ syntax: HandheldSyntax,
        isolation: isolated (any Actor)? = #isolation,
        send: (String) async throws -> Void,
        receive: () async throws -> String
    ) async {
        switch syntax {
        case .spaced:
            try? await send(on ? "AI 1" : "AI 0")
            _ = try? await receive()
        case .hfForm:
            // A set with no reply is verified with `ID` (kenwood.c:454-465);
            // a rejection (`?`) arrives before the `ID` reply.
            do {
                try await send(on ? "AI1" : "AI0")
                try await send("ID")
                for _ in 0..<2 {
                    if try await receive().hasPrefix("ID") { break }
                }
            } catch {}
        }
    }
}
