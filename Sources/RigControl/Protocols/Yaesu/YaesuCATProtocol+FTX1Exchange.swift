import Foundation

// FTX-1 checked exchanges (Hamlib upstream master c615128f2).
//
// A newcat set is verified with a trailing `ID;` (YaesuCATProtocol+SetCommand
// .swift). On the FTX-1 Hamlib checks the two settings it can read back,
// `PC` (RF power) and `EX` (menu items), with a fuller exchange:
//
//   AI;  <setting>;  <read of the same item>;  ID;
//
// Everything before the `AI` reply was left from earlier commands and is
// skipped; after it come `?;` if the radio refused the setting, the read's
// reply and `ID0840;`. With auto information on (`AI1;`) the radio's
// unrequested frames are skipped; with it off, any other reply is a protocol
// error and the exchange is tried once more.
//
//   - EX: `ftx1_ex_exchange` / `ftx1_set_ex_checked`
//     (`ftx1/ftx1_ext.c:69-372@c615128f2`, Hamlib d737b6f90, a8b4d4fd3).
//   - PC: `ftx1_power_exchange` (`ftx1/ftx1_audio.c:451-616@c615128f2`,
//     Hamlib 5ee2c622a, f3ee70597, 4ddd3c7d1, 65085e27f).
//
// Every exchange ends with the same `ID0840;`, so one that stopped before its
// last reply (a timeout, too many replies) can leave replies that arrive
// during the next one, after its flush, and pass for its own. After such an
// exchange, the next FTX-1 menu or power operation first reads a marker menu
// item and skips everything up to the marker's reply: the radio answers in
// order, so every late reply comes before it (`ftx1_ex_resync` /
// `ftx1_ex_settle`, `ftx1_ext.c:227-311@c615128f2`; Hamlib a8b4d4fd3,
// 4ddd3c7d1, 72d2200d2, 76082c81c). The marker rotates through eight DISPLAY
// items so that a resync that itself stopped early can't have its late reply
// taken for the next resync's.
//
// Divergence: Hamlib writes each command separately so the port's 50 ms
// post-write delay separates them (the radio loses a command sent straight
// after another at 115200). We write each command separately too, but add no
// delay of our own; that gap is a hardware-timing concern, not verified here.

/// FTX-1 exchange state held by `YaesuCATProtocol` (Hamlib keeps the same two
/// fields in `newcat_priv_data`, `newcat.h:156-157@c615128f2`).
struct FTX1ExchangeState: Sendable {
    /// An exchange stopped before its last reply; resync before the next.
    var unfinished = false
    /// Resyncs so far, which picks the next marker.
    var resyncs = 0
}

extension YaesuCATProtocol {

    /// `FTX1_RADIO_ID` (`ftx1/ftx1.h:38@c615128f2`).
    static let ftx1IDReply = "ID0840"

    /// Replies an exchange or resync reads before giving up
    /// (`FTX1_EX_FRAMES` / `FTX1_PC_FRAMES`).
    static let ftx1ExchangeFrameBudget = 256

    /// Marker menu items for a resync (`ftx1_ex_markers`, `ftx1_ext.c:227-231`).
    static let ftx1ResyncMarkers = [
        "EX040102", "EX040103", "EX040104", "EX040105",
        "EX040106", "EX040107", "EX040108", "EX040201",
    ]

    /// The replies to one exchange, between the `AI` reply and the ID reply.
    struct FTX1ExchangeReplies {
        /// The radio answered `AI1;`: unrequested frames are expected.
        var autoInformation: Bool
        /// Every reply after the `AI` reply, without the closing ID reply.
        var replies: [String]
    }

    /// Resyncs the reply stream if the last exchange stopped early
    /// (`ftx1_ex_settle`, `ftx1_ext.c:292-311`).
    ///
    /// - Throws: The read's error if the marker's reply doesn't arrive,
    ///   `RigError.invalidResponse` after too many replies before it.
    func ftx1Settle() async throws {
        guard ftx1Exchange.unfinished else { return }
        let marker = Self.ftx1ResyncMarkers[ftx1Exchange.resyncs % Self.ftx1ResyncMarkers.count]
        ftx1Exchange.resyncs += 1
        try await sendCommand(marker)
        for _ in 0..<Self.ftx1ExchangeFrameBudget {
            let reply: String
            do {
                reply = try await receiveResponse()
            } catch {
                try? await transport.flush()
                throw error
            }
            if reply.hasPrefix(marker) {
                ftx1Exchange.unfinished = false
                return
            }
        }
        try? await transport.flush()
        throw RigError.invalidResponse
    }

    /// Runs `AI;`, `commands`, `ID;` and returns the replies after the `AI`
    /// reply. Marks the stream unsettled until the ID reply has been read.
    ///
    /// - Returns: `nil` after too many replies (Hamlib's `-RIG_EPROTO`).
    /// - Throws: The read's error if the ID reply doesn't arrive.
    func ftx1RunExchange(_ commands: [String]) async throws -> FTX1ExchangeReplies? {
        try await transport.flush()
        ftx1Exchange.unfinished = true
        for command in ["AI"] + commands + ["ID"] {
            try await sendCommand(command)
        }

        var fenced = false
        var result = FTX1ExchangeReplies(autoInformation: false, replies: [])
        for _ in 0..<Self.ftx1ExchangeFrameBudget {
            let reply: String
            do {
                reply = try await receiveResponse()
            } catch {
                try? await transport.flush()
                throw error
            }
            if reply == "AI0" || reply == "AI1" {
                result.autoInformation = reply == "AI1"
                if !fenced {
                    fenced = true
                    continue
                }
            }
            guard fenced else { continue }   // left from an earlier command
            if reply == Self.ftx1IDReply {
                ftx1Exchange.unfinished = false
                return result
            }
            result.replies.append(reply)
        }
        try? await transport.flush()
        return nil
    }

    /// How one checked `EX` exchange ended.
    private enum FTX1MenuOutcome {
        case accepted
        /// One `?;` and no value: the radio refused the read, or refused the
        /// setting and the read's reply was lost (`FTX1_EX_UNREAD`).
        case unread
        case protocolError
        case rejected(String)
    }

    /// Sends an `EX` menu setting and checks that the radio now holds it
    /// (`ftx1_set_ex_checked`, `ftx1_ext.c:328-372@c615128f2`, Hamlib
    /// d737b6f90).
    ///
    /// The setting took if the radio reads back the value sent: it rounds
    /// some values silently, and answers `?;` to some values it already
    /// holds (FM DIAL STEP 20 kHz, 25 kHz and Auto, Hamlib 7794ae412).
    ///
    /// - Parameter command: The setting without `;`, `EXggssii<value>`.
    /// - Throws: `RigError.commandFailed` if the radio refused it or holds
    ///   another value, `RigError.invalidResponse` for replies that don't fit
    ///   twice, and the read's error if the radio stops answering.
    func ftx1SetMenuChecked(_ command: String) async throws {
        guard command.hasPrefix("EX"), command.count > 8 else {
            throw RigError.invalidParameter("Not an FTX-1 menu setting: \(command)")
        }
        try await ftx1Settle()
        let first = try await ftx1MenuAttempt(command)
        switch first {
        case .accepted: return
        case .rejected(let message): throw RigError.commandFailed(message)
        case .unread, .protocolError: break
        }
        try await ftx1Settle()
        switch try await ftx1MenuAttempt(command) {
        case .accepted:
            return
        case .rejected(let message):
            throw RigError.commandFailed(message)
        case .protocolError:
            throw RigError.invalidResponse
        case .unread:
            // Twice unread: the radio won't read this item back, but it
            // didn't refuse the setting. Once is ambiguous.
            if case .unread = first { return }
            throw RigError.invalidResponse
        }
    }

    /// One checked `EX` exchange (`ftx1_ex_exchange`, `ftx1_ext.c:69-221`).
    private func ftx1MenuAttempt(_ command: String) async throws -> FTX1MenuOutcome {
        let address = String(command.prefix(8))
        let sent = command.dropFirst(8)
        guard let exchange = try await ftx1RunExchange([command, address]) else {
            return .protocolError
        }

        var refusals = 0
        var value: Substring?
        var unrequested = false
        for reply in exchange.replies {
            if reply == "?" {
                refusals += 1
            } else if reply.hasPrefix(address) {
                // The read's reply; with AI on, an echo of the change too.
                value = reply.dropFirst(8)
            } else {
                unrequested = true
            }
        }
        if unrequested && !exchange.autoInformation { return .protocolError }

        guard let value else {
            // No value: a `?;` for the setting, if any, came first.
            if refusals > 1 { return .rejected("Radio rejected \(command);") }
            return refusals == 0 ? .protocolError : .unread
        }
        guard value == sent else {
            return .rejected("Radio kept \(address)\(value) after \(command);")
        }
        return .accepted
    }
}
