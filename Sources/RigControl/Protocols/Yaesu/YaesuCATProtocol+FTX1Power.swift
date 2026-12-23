import Foundation

// FTX-1 RF power. The FTX-1's `PC` carries a head digit before the
// watts: `PC1nnn;` on the field head (0.5-10 W) and `PC2nnn;` with the
// Optima / SPA-1 amplifier (5-100 W). Hamlib `ftx1_set_power` /
// `ftx1_get_power` (`ftx1/ftx1_audio.c:940-1031@c615128f2`). Through v1.3.1
// we sent the plain newcat `PCnnn;` and read the head digit as part of the
// watts (`PC1005` read as 100 W).
//
// rigctld fractions use the head's maximum: 10 W on the field head on
// either supply, 100 W on the SPA-1 (Hamlib 669596180 dropped the 6 W
// battery scale that 8dc5d39e1 had added; on battery the radio limits the
// power itself). We read the head from `PC;` on every operation rather than
// once at open, so a reply can't be read on one head's scale and converted
// on the other's (Hamlib a0dc55d87).
//
// A setting goes through the checked exchange (`AI;`, setting, `PC;`, `ID;`,
// YaesuCATProtocol+FTX1Exchange.swift) and is judged by the `PC;` readback
// (Hamlib 5ee2c622a, 65085e27f). Divergence, needs-decision: the radio
// limits a setting to the band's MAX POWER menu, QRP MODE or the battery
// limit and reads back the limited value. Hamlib 9c1ad5fac counts a lower
// readback as done only if those menus explain it, which on battery means
// probing by setting one step above the limit. We accept any lower readback
// from the same head without reading the menus or probing.

extension YaesuCATProtocol {

    /// Which FTX-1 head a `PC` reply came from.
    enum FTX1PowerHead: Equatable {
        /// Field head, `PC1`: 0.5-10 W (6 W on battery).
        case field
        /// Optima / SPA-1 amplifier, `PC2`: 5-100 W.
        case spa1
    }

    /// Sets FTX-1 power in watts, in the form the attached head takes.
    ///
    /// Reads `PC;` first to find the head, as Hamlib does when it hasn't
    /// detected it at open (`ftx1_audio.c:959-969@c615128f2`). Hamlib's open
    /// no longer probes the supply (669596180); a field head on battery
    /// limits the setting to its battery MAX POWER menu itself.
    ///
    /// - Parameter watts: Output power. Clamped to 5-100 W on the SPA-1
    ///   and 0.5-10 W on the field head, where 0 sends Hamlib's 0.5 W
    ///   minimum (`PC10.5;`).
    func setFTX1Power(_ watts: Int) async throws {
        let head = try await ftx1ReadHeadForSetting()
        let tenths: Int
        switch head {
        case .spa1: tenths = min(max(watts, 5), 100) * 10
        case .field: tenths = watts < 1 ? 5 : min(watts, 10) * 10
        }
        try await ftx1SendPower(tenths: tenths, head: head)
    }

    /// Internal rigctld path; nil means this radio uses the catalog scale.
    func setDynamicPowerFraction(_ fraction: Double) async throws -> Int? {
        try await withCATTransaction {
            try await setDynamicPowerFractionInTransaction(fraction)
        }
    }

    private func setDynamicPowerFractionInTransaction(_ fraction: Double) async throws -> Int? {
        guard quirks.usesFTX1PowerCommands else {
            return try await setNewcatPowerFractionInTransaction(fraction)
        }
        guard fraction.isFinite, (0...1).contains(fraction) else {
            throw RigError.invalidParameter("Power fraction must be between 0 and 1")
        }
        let head = try await ftx1ReadHeadForSetting()
        // Round to the radio's step before formatting: tenths of a watt on
        // the field head, whole watts on the SPA-1, which Hamlib truncated
        // before a52850917 (`ftx1_audio.c:974-991@c615128f2`).
        let tenths: Int
        switch head {
        case .spa1: tenths = max(5, Int((fraction * 100).rounded())) * 10
        case .field: tenths = max(5, Int((fraction * 100).rounded()))
        }
        try await ftx1SendPower(tenths: tenths, head: head)
        return Int((Double(tenths) / 10).rounded())
    }

    /// Reads the head before a setting, after a resync if an exchange
    /// stopped early. Divergence: Hamlib reads `PC;` here without a resync
    /// and resyncs before the exchange; a late reply could then pass for
    /// this read, so we resync first.
    private func ftx1ReadHeadForSetting() async throws -> FTX1PowerHead {
        try await ftx1Settle()
        try await sendCommand("PC")
        return try Self.parseFTX1PowerReading(try await receiveResponse()).head
    }

    /// Sends `PC` and checks it against the readback
    /// (`ftx1_send_power` / `ftx1_power_exchange_retry`,
    /// `ftx1_audio.c:589-616,893-924@c615128f2`).
    ///
    /// - Throws: `RigError.commandFailed` if the radio refused the setting or
    ///   reads back more than was set, `RigError.invalidResponse` if the
    ///   replies don't fit twice, and the read's error if the radio stops
    ///   answering.
    private func ftx1SendPower(tenths: Int, head: FTX1PowerHead) async throws {
        let command = Self.ftx1PowerCommand(tenths: tenths, head: head)
        var readback = try await ftx1PowerAttempt(command, head: head)
        if readback == nil {
            readback = try await ftx1PowerAttempt(command, head: head)
        }
        guard let readback else { throw RigError.invalidResponse }
        switch readback {
        case .rejected:
            throw RigError.commandFailed("Radio rejected \(command);")
        case .tenths(let held) where held > tenths:
            throw RigError.commandFailed("Radio read back \(Double(held) / 10) W after \(command);")
        case .tenths:
            // Equal, or below: the radio's own limit (needs-decision above).
            return
        }
    }

    private enum FTX1PowerReadback {
        case rejected
        case tenths(Int)
    }

    /// One exchange (`ftx1_power_exchange`, `ftx1_audio.c:451-566`); nil for
    /// replies that don't fit (Hamlib's `-RIG_EPROTO`, tried once more).
    private func ftx1PowerAttempt(_ command: String, head: FTX1PowerHead) async throws -> FTX1PowerReadback? {
        try await ftx1Settle()
        guard let exchange = try await ftx1RunExchange([command, "PC"]) else { return nil }
        var refusals = 0
        var powers = 0
        var power: String?
        var unrequested = false
        var outOfOrder = false
        for reply in exchange.replies {
            if reply == "?" {
                // The setting's ?; comes before the PC; reply.
                outOfOrder = outOfOrder || powers > 0
                refusals += 1
            } else if reply.hasPrefix("PC") {
                // With AI on, the radio echoes a change as a PC frame first;
                // the last one is the readback.
                power = reply
                powers += 1
            } else {
                unrequested = true
            }
        }
        guard !outOfOrder, refusals <= 1, let power,
              exchange.autoInformation || (!unrequested && powers == 1),
              let reading = try? Self.parseFTX1PowerReading(power),
              reading.head == head else {
            return nil
        }
        return refusals > 0 ? .rejected : .tenths(Int((reading.watts * 10).rounded()))
    }

    /// Reads the head and fractional watts together to avoid stale scaling.
    func dynamicPowerFraction() async throws -> Double? {
        try await withCATTransaction {
            try await dynamicPowerFractionInTransaction()
        }
    }

    private func dynamicPowerFractionInTransaction() async throws -> Double? {
        guard quirks.usesFTX1PowerCommands else { return nil }
        try await sendCommand("PC")
        let reading = try Self.parseFTX1PowerReading(try await receiveResponse())
        return reading.watts / (reading.head == .field ? 10 : 100)
    }

    /// Full-scale watts for rigctld `power2mW` / `mW2power`; nil on radios
    /// that use the catalog scale.
    ///
    /// Hamlib `ftx1_power2mW` / `ftx1_mW2power`
    /// (`ftx1_audio.c:1612-1648@c615128f2`) scale by the head: 10 W on a
    /// field head, 100 W on the SPA-1. Hamlib keeps the head from its open
    /// probe; we read `PC;` here instead, as for every other power operation.
    ///
    /// - Throws: `RigError.unsupportedOperation` when the head can't be read:
    ///   Hamlib a0dc55d87 returns `-RIG_ENAVAIL` with no head rather than
    ///   guessing the SPA-1's 100 W, as we did before.
    func dynamicPowerScaleWatts() async throws -> Double? {
        guard quirks.usesFTX1PowerCommands else { return nil }
        let head: FTX1PowerHead
        do {
            head = try await withCATTransaction { () async throws -> FTX1PowerHead in
                try await sendCommand("PC")
                return try Self.parseFTX1PowerReading(try await receiveResponse()).head
            }
        } catch {
            throw RigError.unsupportedOperation("FTX-1 head unknown; no RF power scale")
        }
        return head == .field ? 10 : 100
    }

    /// The `PC` setting for `tenths` of a watt on `head`
    /// (`ftx1_format_power`, `ftx1_audio.c:572-586@c615128f2`).
    static func ftx1PowerCommand(tenths: Int, head: FTX1PowerHead) -> String {
        switch head {
        case .spa1:
            return String(format: "PC2%03d", tenths / 10)
        case .field where tenths % 10 == 0:
            return String(format: "PC1%03d", tenths / 10)
        case .field:
            return "PC1\(tenths / 10).\(tenths % 10)"
        }
    }

    /// Parses an FTX-1 `PC` reply (without the `;`): `PC1005`, `PC10.5`
    /// or `PC2050`.
    ///
    /// - Returns: The head, and the power rounded to whole watts
    /// - Throws: `RigError.invalidResponse` if the reply isn't one of
    ///   those forms
    static func parseFTX1Power(_ response: String) throws -> (head: FTX1PowerHead, watts: Int) {
        let reading = try parseFTX1PowerReading(response)
        return (reading.head, Int(reading.watts.rounded()))
    }

    /// Hamlib `ftx1_parse_power` (`ftx1_audio.c:232-266@c615128f2`, from
    /// 5ee2c622a): the radio sends exactly `PC1ddd`, `PC1d.d` (field head,
    /// tenths below 10 W) and `PC2ddd`. Before that port we also took
    /// `PC1dd.d`, which the radio never sends.
    private static func parseFTX1PowerReading(_ response: String) throws -> (head: FTX1PowerHead, watts: Double) {
        let bytes = Array(response.utf8)
        guard bytes.count == 6, bytes[0] == UInt8(ascii: "P"), bytes[1] == UInt8(ascii: "C") else {
            throw RigError.invalidResponse
        }
        func digit(_ byte: UInt8) -> Int? {
            (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) ? Int(byte - UInt8(ascii: "0")) : nil
        }
        let head: FTX1PowerHead
        let watts: Double
        if bytes[2] == UInt8(ascii: "1"), let whole = digit(bytes[3]), bytes[4] == UInt8(ascii: "."),
           let tenth = digit(bytes[5]) {
            head = .field
            watts = Double(whole * 10 + tenth) / 10
        } else if let a = digit(bytes[3]), let b = digit(bytes[4]), let c = digit(bytes[5]),
                  bytes[2] == UInt8(ascii: "1") || bytes[2] == UInt8(ascii: "2") {
            head = bytes[2] == UInt8(ascii: "1") ? .field : .spa1
            watts = Double(a * 100 + b * 10 + c)
        } else {
            throw RigError.invalidResponse
        }
        // Range check kept from v1.3.x: a value outside the head's range
        // can't be scaled to the public API.
        guard (head == .field ? 0.5...10.0 : 5.0...100.0).contains(watts) else {
            throw RigError.invalidResponse
        }
        return (head, watts)
    }
}
