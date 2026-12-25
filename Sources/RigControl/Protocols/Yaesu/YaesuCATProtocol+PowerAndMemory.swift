import Foundation

extension YaesuCATProtocol {
    // MARK: - Power State

    /// Powers the radio on or places it in standby.
    ///
    /// Command: `PS1;` (power on) or `PS0;` (standby / power off).
    ///
    /// Power-on sends `PS1;` twice 1.2 s apart (the first only wakes the
    /// radio) and then polls `FA;` for up to about 10 s, so it returns once
    /// the radio is answering. Not all radios support remote power-on via CAT.
    ///
    /// - Parameter on: `true` to power on, `false` for standby
    /// - Throws: `RigError.timeout` if the radio doesn't answer after
    ///   power-on; other `RigError`s if the write fails
    public func setPowerState(_ on: Bool) async throws {
        try await withCATTransaction {
            try await setPowerStateInTransaction(on)
        }
    }

    func setPowerStateInTransaction(_ on: Bool) async throws {
        // Hamlib `newcat_set_powerstat` (newcat.c:3719-3800). Pre-v1.2.19
        // this wrote PS once and waited out a reply that never comes.
        guard on else {
            // Power off: write PS0; and read nothing (newcat.c:3763-3767).
            try await sendCommand("PS0")
            return
        }

        // Power on: the first PS1; only wakes the CAT processor, so send it
        // again after 1.2 s, then poll FA until the radio answers.
        // Divergence: Hamlib also closes and reopens the port on
        // everything but the FT-991 because some radios reset their USB
        // serial port while powering up; reopening is left to the caller.
        try await sendCommand("PS1")
        try await Task.sleep(nanoseconds: Self.powerOnWakeDelay)
        try await sendCommand("PS1")
        for _ in 0..<Self.powerOnPollAttempts {
            try await Task.sleep(nanoseconds: Self.powerOnPollInterval)
            try await transport.flush()
            if (try? await getFrequencyInTransaction(vfo: .a)) != nil {
                return
            }
        }
        throw RigError.timeout
    }

    /// Delay between the wake-up `PS1;` and the real one (Hamlib 1.2 s).
    static let powerOnWakeDelay: UInt64 = 1_200_000_000
    /// Wait between `FA;` polls after power-on (Hamlib 1 s).
    static let powerOnPollInterval: UInt64 = 1_000_000_000
    /// `FA;` polls before giving up, about 10 s with timeouts (Hamlib 8).
    static let powerOnPollAttempts = 8

    /// Returns `true` if the radio is powered on and responding.
    ///
    /// Queries power status via `PS;`. A successful response means on; a
    /// timeout means off or in standby.
    ///
    /// - Returns: `true` if responding and powered on
    /// - Throws: `RigError.notConnected` if the transport is not open
    public func getPowerState() async throws -> Bool {
        try await withCATTransaction {
            try await getPowerStateInTransaction()
        }
    }

    func getPowerStateInTransaction() async throws -> Bool {
        do {
            try await sendCommand("PS")
            let response = try await receiveResponse()
            // Response: PSn (1 = on, 0 = standby)
            guard response.hasPrefix("PS"), response.count >= 3 else { return false }
            let idx = response.index(response.startIndex, offsetBy: 2)
            return response[idx] == "1"
        } catch {
            return false
        }
    }

    /// Rescales a level between two full-scale ranges with rounding,
    /// clamping the input to `0...from`. Mirrors Hamlib's `val / step + 0.5`.
    static func scale(_ value: Int, from: Int, to: Int) -> Int {
        guard from > 0, to > 0 else { return 0 }
        let clamped = min(max(value, 0), from)
        return (clamped * to + from / 2) / from
    }
}
