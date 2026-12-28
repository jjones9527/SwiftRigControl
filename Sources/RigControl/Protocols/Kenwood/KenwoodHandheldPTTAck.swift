import Foundation

// MARK: - TX/RX acknowledgement on Kenwood handhelds and mobiles
//
// The TH and TM families answer `TX` and `RX` (the TH-D72 with `TX 0` and
// `RX`; Hamlib reads that ack in th.c:1809 `th_set_ptt` and tmd710.c:2391).
// Through v1.4.1 the library sent them without reading the reply, and these
// protocols did not flush input before a command as Hamlib's Kenwood layer
// does, so each PTT cycle left a reply behind for the next command to take as
// its own. Found on the TH-D72 on 2026-12-10: after an unkey the next `BY 0`
// read a stale `N` and failed. Since wave 7 (2026-12-28) they also flush once
// per operation and read past wrong-prefix replies (`KenwoodReplyMatching`).

/// Reads the acknowledgement of a `TX` or `RX` command, skipping unsolicited
/// lines (APRS / NMEA on the TH-D72) the way the busy-flag read does.
///
/// - Parameters:
///   - enabled: `true` for `TX`, `false` for `RX`.
///   - isolation: The caller's actor, so `receive` runs where it was made.
///   - receive: Reads one terminated reply.
/// - Throws: `RigError.commandFailed` if the radio answers `N` or `?`, and
///   `RigError.invalidResponse` if no acknowledgement arrives in 32 lines.
func readKenwoodPTTAck(
    enabled: Bool,
    isolation: isolated (any Actor)? = #isolation,
    receive: () async throws -> String
) async throws {
    let command = enabled ? "TX" : "RX"
    for _ in 0..<32 {
        let reply = try await receive()
        if reply == "N" || reply == "?" {
            throw RigError.commandFailed("Radio rejected \(command)")
        }
        if reply == command || reply.hasPrefix(command + " ") { return }
    }
    throw RigError.invalidResponse
}
