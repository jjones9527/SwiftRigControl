import Foundation

// MARK: - K3 / KX RFPOWER as a fraction (k3_set_level / k3_get_level)
//
// Hamlib at 814b01163 scales RFPOWER by `k3_get_maxpower` (k3.c:2387-2439):
// 110 W when `OM` lists a KPA3 or KPA100 (`P`, elecraft.c:222, 277), else on
// the KX2 / KX3 a per-band limit read with `BN`, else 15 W. Writes use the
// K22 form `PCnnnr` (k3.c:2673-2676): above 15 W, whole watts with r = 1;
// otherwise tenths of a watt with r = 0. Reads take `PCnnn` or `PCnnnr`
// back the same way (k3.c:3048-3075). The K2 (kenwood_set_level) and the
// K4 (k4_set_level, ElecraftProtocol+K4Power.swift) are not affected.
// `setPower(_:)` in watts keeps the plain `PCnnn` form.

extension ElecraftProtocol {

    /// `k3_get_maxpower` (k3.c:2387-2439): the full scale for RFPOWER.
    ///
    /// - Throws: `RigError.invalidResponse` for a malformed `OM` or `BN`
    ///   reply. (Hamlib returns the error code itself as the maximum.)
    func k3MaxPowerWatts() async throws -> Int {
        if try await optionModules().contains("P") { return 110 }
        guard model == .kx2 || model == .kx3 else { return 15 }
        // kenwood_safe_transaction(rig, "BN", levelbuf, ..., 4), then
        // sscanf("BN%d"); an unparsed band stays -1 and is 3 W.
        try await sendCommand("BN")
        let reply = try await receiveResponse()
        guard reply.hasPrefix("BN"), reply.utf8.count == 4 else { throw RigError.invalidResponse }
        switch Int(reply.dropFirst(2)) ?? -1 {
        case 1...5: return 15
        case 0, 6...9: return 12        // 160 m, 17-10 m
        case 10: return 10              // 6 m
        default: return 3               // transverter bands
        }
    }

    /// The `PCnnnr` set command for a fraction of `maxPower`, as
    /// `k3_set_level` formats it (k3.c:2673-2676): `pwr` is the `float`
    /// product, printed with `%03.f` as watts above 15 W and as tenths
    /// otherwise.
    static func k3PowerCommand(fraction: Double, maxPower: Int) -> String {
        let pwr = Float(fraction) * Float(maxPower)
        let high = pwr > 15
        return String(format: "PC%03.f", high ? Double(pwr) : 10.0 * Double(pwr)) + (high ? "1" : "0")
    }

    /// The fraction `k3_get_level` reads from a `PC` reply (k3.c:3048-3075):
    /// a 6-character `PCnnn0` is tenths of a watt, `PCnnn1` and the plain
    /// `PCnnn` whole watts, each over `maxPower`, kept as Hamlib's `float`.
    ///
    /// - Throws: `RigError.invalidResponse` for any other length
    ///   (`-RIG_EPROTO`) or no leading digits.
    static func k3PowerFraction(reply: String, maxPower: Int) throws -> Double {
        let bytes = Array(reply.utf8)
        guard reply.hasPrefix("PC"), bytes.count == 5 || bytes.count == 6 else { throw RigError.invalidResponse }
        // sscanf(levelbuf + 2, "%3d", &lvl).
        let digits = bytes[2..<5].prefix { (48...57).contains($0) }
        guard !digits.isEmpty else { throw RigError.invalidResponse }
        let level = digits.reduce(0) { $0 * 10 + Int($1 - 48) }
        if bytes.count == 6, bytes[5] == UInt8(ascii: "0") {
            return Double(Float(Double(level) / 10.0 / Double(maxPower)))
        }
        return Double(Float(level) / Float(maxPower))
    }

    /// Sets RFPOWER as a 0–1 fraction of `k3_get_maxpower` on the K3, K3S,
    /// KX2 and KX3. Nil on the K2 and K4.
    ///
    /// - Returns: The power written, rounded to whole watts.
    func setK3PowerFraction(_ fraction: Double) async throws -> Int? {
        guard usesK3PowerForm else { return nil }
        guard fraction.isFinite, (0...1).contains(fraction) else {
            throw RigError.invalidParameter("Power fraction must be between 0 and 1")
        }
        return try await withCATTransaction {
            let maxPower = try await k3MaxPowerWatts()
            try await sendSetCommand(Self.k3PowerCommand(fraction: fraction, maxPower: maxPower))
            return Int((Double(Float(fraction) * Float(maxPower))).rounded())
        }
    }

    /// `k3_get_maxpower` for rigctld `power2mW` (`k3_power2mW`,
    /// k3.c:2443-2453) on the K3, K3S, KX2 and KX3. Nil on the K2 and K4.
    func k3PowerScaleWatts() async throws -> Int? {
        guard usesK3PowerForm else { return nil }
        return try await withCATTransaction { try await k3MaxPowerWatts() }
    }

    /// Reads RFPOWER as a fraction of `k3_get_maxpower` on the K3, K3S, KX2
    /// and KX3: `PC` first, then the maximum, as `k3_get_level` orders them.
    /// Nil on the K2 and K4.
    func k3PowerFraction() async throws -> Double? {
        guard usesK3PowerForm else { return nil }
        return try await withCATTransaction {
            try await sendCommand("PC")
            let reply = try await receiveResponse()
            // The length is checked before the maximum is read.
            guard reply.hasPrefix("PC"), (5...6).contains(reply.utf8.count) else { throw RigError.invalidResponse }
            let maxPower = try await k3MaxPowerWatts()
            return try Self.k3PowerFraction(reply: reply, maxPower: maxPower)
        }
    }
}
