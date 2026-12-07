import Foundation

// SWR for the Orion, Orion II and Eagle (`tt565_get_level`, orion.c:1409-1476).
// `?S` answers `@STF<fwd>R<rev>S<swr>` while transmitting and `@SRM<main>S<sub>`
// while receiving.
//
// - Orion and Orion II: the SWR is the number after the `S` that follows the first
//   five characters of the reply, divided by 256; below 1 it reports 9.99 (a high
//   SWR). Receiving reports 0.
// - Eagle (TT-599): the reply is `@STF<fwd watts>R<rev watts x 10>`. The SWR is
//   `(1 + sqrt(rev / fwd)) / (1 - sqrt(rev / fwd))`, 0 with no forward power and 9.99
//   when forward equals reflected (or the result is below 1).
//
// Hamlib also lists SWR for the Argonaut, Jupiter, Pegasus and Omni VII; those use
// other command sets. Mock-tested only.

extension TenTecOrionProtocol {

    public func getSWR() async throws -> MeterReading {
        try await withCATTransaction { try await getSWRInTransaction() }
    }

    func getSWRInTransaction() async throws -> MeterReading {
        try requireSWR()
        try await sendQuery([0x53])  // `?S`
        let reply = String(decoding: try await readResponse(), as: UTF8.self)
        let ratio = try Self.swr(fromStatus: reply, isEagle: radioModel == .eagle)
        return MeterReading(kind: .swr, raw: Int((ratio * 256).rounded()),
                            normalized: min(max((ratio - 1) / 9, 0), 1), physicalValue: ratio)
    }

    private func requireSWR() throws {
        guard capabilities.supportsSWRMeter else {
            throw RigError.unsupportedOperation("SWR meter is not available on this radio")
        }
    }

    /// `reply` is the `?S` answer without its `@` marker and CR.
    static func swr(fromStatus reply: String, isEagle: Bool) throws -> Double {
        let chars = Array(reply)
        // Hamlib's `lvl_len < 5` counts the `@` marker.
        guard chars.count >= 4, chars[0] == "S" else { throw RigError.invalidResponse }
        guard chars[1] == "T" else { return 0 }   // receiving
        if isEagle {
            guard let forward = number(after: "F", in: chars), let reflected = number(after: "R", in: chars) else {
                throw RigError.invalidResponse
            }
            let ref = reflected / 10
            var swr: Double
            if forward == 0 {
                swr = 0
            } else if forward == ref {
                swr = 9.99
            } else {
                swr = (1 + (ref / forward).squareRoot()) / (1 - (ref / forward).squareRoot())
            }
            if swr < 1 { swr = 9.99 }   // also catches no forward power (orion.c:1455)
            return swr
        }
        // `strchr(lvlbuf + 5, 'S')`: a reply index of 4 once the marker is gone.
        guard chars.count > 4, let marker = chars[4...].firstIndex(of: "S"),
              let counts = number(after: nil, in: chars, from: marker + 1) else {
            throw RigError.invalidResponse
        }
        let swr = counts / 256
        return swr < 1 ? 9.99 : swr
    }

    /// The decimal number following the first `marker` (or at `from`), as `atof` reads it.
    private static func number(after marker: Character?, in chars: [Character], from start: Int? = nil) -> Double? {
        let begin: Int
        if let start { begin = start } else if let marker, let at = chars.firstIndex(of: marker) { begin = at + 1 } else { return nil }
        let digits = chars[begin...].prefix { $0.isNumber || $0 == "." }
        return Double(String(digits))
    }

    public func getRFPowerOut() async throws -> MeterReading {
        throw RigError.unsupportedOperation("RF power meter is not implemented for this radio")
    }
    public func getALC() async throws -> MeterReading {
        throw RigError.unsupportedOperation("ALC meter is not available on this radio")
    }
    public func getComp() async throws -> MeterReading {
        throw RigError.unsupportedOperation("Compressor meter is not available on this radio")
    }
    public func getVoltage() async throws -> MeterReading {
        throw RigError.unsupportedOperation("Voltage meter is not available on this radio")
    }
    public func getCurrent() async throws -> MeterReading {
        throw RigError.unsupportedOperation("Current meter is not available on this radio")
    }
}
