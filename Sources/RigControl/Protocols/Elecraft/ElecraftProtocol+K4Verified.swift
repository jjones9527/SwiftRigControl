import Foundation

// MARK: - K4 verified frequency and split writes
//
// Hamlib `8963b31` ("verify retained K4 frequency and split state",
// k3.c `k4_set_freq` / `k4_set_split_vfo` / `k4_confirm_value`):
//
// - Read the current value first; if it already matches, only confirm it.
// - Otherwise send the change once and confirm the readback. K4 CAT replies
//   are untagged, so a matching notification can precede a rollback: require
//   two consecutive matching reads, 50 ms apart, within the port timeout.
//   One monotonic deadline covers every readback (`db99ad4`, `04dc309`): each
//   read waits only for the time left, and a reply that arrives after the
//   deadline is discarded, so a late match cannot turn an expired
//   confirmation into success.
// - If the old value is retained across the window, the K4 refused the change.
// - K4 split uses `FT` alone. `FR` cancels K4 split, so the shared
//   `FR0` + `FT1` sequence would briefly drop split.
// - Replies are strict: `FA`/`FB` plus 11 digits within 100 kHz–54 MHz;
//   `FT` plus one digit, 0 or 1.

extension ElecraftProtocol {

    /// Pause between K4 confirmation reads (`k4_confirm_value`, 50 ms).
    static let k4ConfirmInterval: UInt64 = 50_000_000

    /// Reads `FA`, `FB` or `FT` with the K4's strict reply contract.
    ///
    /// - Parameter timeout: How long to wait for the reply; defaults to the port timeout.
    func k4ReadValue(_ command: String, timeout: TimeInterval? = nil) async throws -> UInt64 {
        try await sendCommand(command)
        let reply = try await receiveResponse(timeout: timeout ?? responseTimeout)
        let isFT = command == "FT"
        guard reply.hasPrefix(command), reply.count == (isFT ? 3 : 13) else {
            throw RigError.invalidResponse
        }
        let digits = reply.dropFirst(2)
        guard digits.allSatisfy({ $0.isASCII && $0.isNumber }), let value = UInt64(digits) else {
            throw RigError.invalidResponse
        }
        if isFT ? value > 1 : !(100_000...54_000_000).contains(value) {
            throw RigError.invalidResponse
        }
        return value
    }

    /// Confirms a K4 value with two consecutive matching reads.
    ///
    /// Mirrors `k4_confirm_value` after `db99ad4`: the loop runs only while more
    /// than the settle interval remains, each readback is bounded by the time
    /// left, and a readback that completes after the deadline is discarded.
    /// Retention (the old value read twice in a row) is judged from completed
    /// readbacks only.
    /// - Parameter alreadyMatched: The pre-write read already matched.
    /// - Throws: `RigError.commandFailed` when the K4 kept its previous value,
    ///   `RigError.timeout` when readback never settled.
    func k4ConfirmValue(_ command: String, requested: UInt64, alreadyMatched: Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(k4ConfirmWindowOverride ?? responseTimeout)
        let settle = Duration.nanoseconds(Int64(Self.k4ConfirmInterval))
        var settleNeeded = alreadyMatched
        var matches = alreadyMatched ? 1 : 0
        var previous: UInt64?
        var observed: UInt64?
        var retained = false

        while deadline - clock.now > (settleNeeded ? settle : .zero) {
            if settleNeeded { try await CATTransactionGate.pause(for: settle) }
            if clock.now >= deadline { break }
            let remaining = deadline - clock.now
            let sample: UInt64
            do {
                sample = try await k4ReadValue(command, timeout: remaining.seconds)
            } catch RigError.timeout {
                break
            }
            if clock.now >= deadline { break }
            observed = sample
            matches = sample == requested ? matches + 1 : 0
            if matches == 2 { return }
            retained = sample != requested && sample == previous
            previous = sample
            settleNeeded = true
        }

        if retained, let observed {
            throw RigError.commandFailed("K4 retained \(command) \(observed); requested \(requested)")
        }
        throw RigError.timeout
    }

    /// Writes a K4 VFO frequency once and confirms the retained value.
    func setK4FrequencyInTransaction(_ hz: UInt64, vfo: VFO) async throws {
        let query = (vfo == .b || vfo == .sub) ? "FB" : "FA"
        let observed = try await k4ReadValue(query)
        if observed == hz {
            try await k4ConfirmValue(query, requested: hz, alreadyMatched: true)
            return
        }
        try await sendSetCommand(String(format: "\(query)%011llu", hz))
        try await k4ConfirmValue(query, requested: hz, alreadyMatched: false)
    }

    /// Changes K4 split with `FT` alone and confirms it (FR cancels split).
    func setK4SplitInTransaction(_ enabled: Bool) async throws {
        let requested: UInt64 = enabled ? 1 : 0
        let observed = try await k4ReadValue("FT")
        if observed == requested {
            try await k4ConfirmValue("FT", requested: requested, alreadyMatched: true)
            return
        }
        try await sendSetCommand(enabled ? "FT1" : "FT0")
        try await k4ConfirmValue("FT", requested: requested, alreadyMatched: false)
    }
}

private extension Duration {
    /// This duration in seconds.
    var seconds: TimeInterval {
        let parts = components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}
