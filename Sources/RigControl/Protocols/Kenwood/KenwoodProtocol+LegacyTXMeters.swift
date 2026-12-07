import Foundation

// TS-850S and TS-870S SWR and ALC meters. Both radios have their own Hamlib
// `get_level`, which selects the meter with `RM<n>` and reads it back with `RM`:
//
// - TS-850S (`ts850_get_level`, ts850.c:436-499): always selects the meter first
//   (`RM1` SWR, `RM3` ALC), then `RM`. The value is `atoi(&reply[3])`, so the reply
//   is `RM<n><digits>`. SWR is `60 / (30 - i) - 1`, with 150 for `i == 30`
//   ("infinity"); ALC is `i / 30`.
// - TS-870S (`ts870s_get_level`, ts870s.c:319-427): reads `RM` first and only
//   selects the meter (`RM1` / `RM3`) when the reply's meter digit differs.
//   ALC is `i / 30`. **Divergence:** Hamlib parses the SWR counts but never
//   assigns `val->f`, so rigctl reports an unset value. This library applies
//   the TS-850S formula, since both radios report SWR on the same 0...30 scale.
//   That scale is unverified for the TS-870S.
//
// TS-450S and TS-690S declare SWR and ALC but use the generic `kenwood_get_level`,
// which has no case for either; they stay unsupported, as they are in Hamlib.

extension KenwoodProtocol {

    /// True for the two radios that use these routines.
    var usesLegacyRMMeters: Bool {
        levelProfile.txMeterStyle == .ts850 || levelProfile.txMeterStyle == .ts870
    }

    func readLegacySWR() async throws -> MeterReading {
        let counts = try await readLegacyMeter(number: 1)
        // `i > 30` cannot come from the radio's 0...30 meter.
        guard counts <= 30 else { throw RigError.invalidResponse }
        let ratio = counts == 30 ? 150.0 : 60.0 / (30.0 - Double(counts)) - 1.0
        return MeterReading(kind: .swr, raw: counts,
                            normalized: min(max((ratio - 1) / 9, 0), 1), physicalValue: ratio)
    }

    func readLegacyALC() async throws -> MeterReading {
        let counts = try await readLegacyMeter(number: 3)
        guard counts <= 30 else { throw RigError.invalidResponse }
        return MeterReading(kind: .alc, raw: counts, normalized: Double(counts) / 30)
    }

    private func readLegacyMeter(number: Int) async throws -> Int {
        if levelProfile.txMeterStyle == .ts870 {
            try await sendCommand("RM")
            let first = try await receiveResponse()
            if let counts = try legacyMeterCounts(first, number: number) { return counts }
        }
        try await sendSetCommand("RM\(number)")
        try await sendCommand("RM")
        let reply = try await receiveResponse()
        guard let counts = try legacyMeterCounts(reply, number: number) else {
            throw RigError.invalidResponse
        }
        return counts
    }

    /// Counts from `RM<n><digits>`, or nil when the radio has another meter selected.
    private func legacyMeterCounts(_ reply: String, number: Int) throws -> Int? {
        let bytes = Array(reply.utf8)
        guard bytes.count >= 4, bytes.starts(with: "RM".utf8),
              (49...51).contains(bytes[2]),
              bytes[3...].allSatisfy({ (48...57).contains($0) }),
              let counts = Int(String(decoding: bytes[3...], as: UTF8.self)) else {
            throw RigError.invalidResponse
        }
        return Int(bytes[2] - 48) == number ? counts : nil
    }
}
