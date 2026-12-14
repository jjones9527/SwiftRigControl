import Foundation

// MARK: - K4 nominal power scale
//
// Hamlib `d5b95d29e` ("use a consistent nominal K4 power scale",
// k3.c:2412-2511@c615128f2):
//
// - One nominal full scale for both conversion directions, for RFPOWER and
//   for the relative forward-power meter: 10 W, or 110 W when `OM` reports
//   the PA (`P`, `k4_nominal_max_mw`, `K4_QRP_MAX_MW` / `K4_QRO_MAX_MW`).
// - Configured power is read with `PCX`, which always answers with explicit
//   units: `PCnnnL` in tenths of a watt (through 10 W), `PCnnnH` in watts,
//   `PCnnnX` on a transverter band (`k4_read_configured_power`).
// - Writes select the low range through 10 W (`PCnnnL`, tenths) and the high
//   range above it (`PCnnnH`), and are refused before submission when the
//   radio is on a transverter band (`k4_set_level`).
//
// Hamlib reads `OM` once at open (`elecraft_open`, elecraft.c:229-237);
// like the KX power meter we read it with each operation so a PA change
// can't leave a stale scale. The K2 and the K3 / KX family are untouched.

extension ElecraftProtocol {

    /// Low-range limit in milliwatts (`K4_QRP_MAX_MW`).
    static let k4QRPMaxMilliwatts = 10_000
    /// Full scale with the PA in milliwatts (`K4_QRO_MAX_MW`).
    static let k4QROMaxMilliwatts = 110_000

    /// Reads `OM` and returns the K4's nominal full scale in milliwatts.
    func k4NominalMaxMilliwatts() async throws -> Int {
        try await sendCommand("OM")
        let options = try await receiveResponse()
        // `kenwood_safe_transaction(rig, "OM", buf, ..., 15)`.
        guard options.hasPrefix("OM"), options.utf8.count == 15,
              options.utf8.allSatisfy({ $0 >= 32 && $0 <= 126 }) else {
            throw RigError.invalidResponse
        }
        return options.dropFirst(2).contains("P") ? Self.k4QROMaxMilliwatts : Self.k4QRPMaxMilliwatts
    }

    /// Reads the configured power with `PCX`, in milliwatts.
    ///
    /// - Parameter nominalMax: The full scale from ``k4NominalMaxMilliwatts()``.
    /// - Throws: `RigError.unsupportedOperation` on a transverter band
    ///   (`-RIG_ENAVAIL`), `RigError.invalidResponse` for a malformed or
    ///   out-of-scale reply (`-RIG_EPROTO`).
    func k4ReadConfiguredPower(nominalMax: Int) async throws -> Int {
        try await sendCommand("PCX")
        let reply = Array(try await receiveResponse().utf8)
        guard reply.count == 6, reply[0] == UInt8(ascii: "P"), reply[1] == UInt8(ascii: "C"),
              reply[2...4].allSatisfy({ (48...57).contains($0) }) else {
            throw RigError.invalidResponse
        }
        let units = reply[2...4].reduce(0) { $0 * 10 + Int($1 - 48) }
        guard units > 0 else { throw RigError.invalidResponse }
        switch reply[5] {
        case UInt8(ascii: "L"):
            guard units * 100 <= Self.k4QRPMaxMilliwatts else { throw RigError.invalidResponse }
            return units * 100
        case UInt8(ascii: "H"):
            guard units * 1000 <= nominalMax else { throw RigError.invalidResponse }
            return units * 1000
        case UInt8(ascii: "X"):
            guard units <= 100 else { throw RigError.invalidResponse }
            throw RigError.unsupportedOperation("K4 is on a transverter band; HF power is unavailable")
        default:
            throw RigError.invalidResponse
        }
    }

    /// Writes `milliwatts` in the range `k4_set_level` selects, after
    /// checking that the radio isn't on a transverter band.
    func k4WritePower(milliwatts: Int, nominalMax: Int) async throws {
        guard milliwatts <= nominalMax else {
            throw RigError.invalidParameter("K4 power is above the \(nominalMax / 1000) W nominal scale")
        }
        let low = milliwatts <= Self.k4QRPMaxMilliwatts
        let units = low ? (milliwatts + 50) / 100 : (milliwatts + 500) / 1000
        guard units > 0 else {
            throw RigError.invalidParameter("K4 power must be above 0 W")
        }
        // Check the range before setting HF power on a transverter band.
        _ = try await k4ReadConfiguredPower(nominalMax: nominalMax)
        try await sendSetCommand(String(format: "PC%03d", units) + (low ? "L" : "H"))
    }

    /// `setPower` on the K4, in watts.
    func setK4PowerInTransaction(_ watts: Int) async throws {
        let nominalMax = try await k4NominalMaxMilliwatts()
        try await k4WritePower(milliwatts: watts * 1000, nominalMax: nominalMax)
    }

    /// `getPower` on the K4, in watts (tenths rounded half up).
    func getK4PowerInTransaction() async throws -> Int {
        let nominalMax = try await k4NominalMaxMilliwatts()
        return (try await k4ReadConfiguredPower(nominalMax: nominalMax) + 500) / 1000
    }

    // MARK: rigctld RFPOWER and power2mW / mW2power

    /// Sets K4 power from a 0–1 fraction of the nominal scale
    /// (`k4_power2mW`, `k4_set_level`). Nil on every other Elecraft.
    ///
    /// - Returns: The power written, rounded to whole watts.
    func setK4PowerFraction(_ fraction: Double) async throws -> Int? {
        guard model == .k4 else { return nil }
        guard fraction.isFinite, (0...1).contains(fraction) else {
            throw RigError.invalidParameter("Power fraction must be between 0 and 1")
        }
        return try await withCATTransaction {
            let nominalMax = try await k4NominalMaxMilliwatts()
            let milliwatts = Int((fraction * Double(nominalMax)).rounded())
            try await k4WritePower(milliwatts: milliwatts, nominalMax: nominalMax)
            return (milliwatts + 500) / 1000
        }
    }

    /// Reads K4 power as a fraction of the nominal scale (`k4_get_level`,
    /// `k4_mW2power`). Nil on every other Elecraft.
    func k4PowerFraction() async throws -> Double? {
        guard model == .k4 else { return nil }
        return try await withCATTransaction {
            let nominalMax = try await k4NominalMaxMilliwatts()
            let milliwatts = try await k4ReadConfiguredPower(nominalMax: nominalMax)
            return min(Double(milliwatts) / Double(nominalMax), 1)
        }
    }

    /// The K4's nominal full scale in watts for rigctld `power2mW` /
    /// `mW2power` (`k4_power2mW` / `k4_mW2power`). Nil on every other Elecraft.
    func k4PowerScaleWatts() async throws -> Double? {
        guard model == .k4 else { return nil }
        return try await withCATTransaction {
            Double(try await k4NominalMaxMilliwatts()) / 1000
        }
    }
}
