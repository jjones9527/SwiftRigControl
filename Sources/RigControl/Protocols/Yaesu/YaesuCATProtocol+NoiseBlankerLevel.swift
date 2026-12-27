import Foundation

// MARK: - Noise-blanker level (`NL`, Hamlib RIG_LEVEL_NB)
//
// `NB` turns the blanker on and off (YaesuCATProtocol+NoiseControl); its
// depth is a separate command, `NL P1 P2P3P4`, 000-010. Hamlib declares
// RIG_LEVEL_NB on the FT-710, FT-891, FT-991(A), FTDX-10 and FTDX-101D/MP
// (`ft710.h:61`, `ft891.h:58`, `ft991.h:59`, `ftdx10.h:61`, `ftdx101.h:60`)
// and on the FTX-1 (`ftx1.c:955-956`), at `ba5c3640c`:
//
// - newcat (`newcat.c:4900-4925`): the value is not scaled (level_gran
//   0...10, `level_gran_yaesu.h:9`); `fpf` is an `int`, so `5` is `NL0005;`
//   and `0.5` is `NL0000;`. The read (`newcat.c:5285`, `6033`) is `NL0;`
//   and returns the digits as the value.
// - FTX-1 (`ftx1_noise.c:139-184`): the value is a fraction,
//   `(int)(val.f * 10)` clamped to 0...10 (so `5` is `NL0010;`), and the
//   read divides by 10, although the FTX-1 keeps the newcat 0...10
//   level_gran. Followed as Hamlib does it.
//
// P1 is the receiver. Hamlib sends `1` for Sub only on the FTDX-101D
// (RIG_TARGETABLE_LEVEL, not excluded at `newcat.c:4919`) and on the FTX-1
// when Sub is current; this adapter's levels carry no VFO, so P1 is `0`
// (Main), as every other Yaesu level here.

extension YaesuCATProtocol {

    /// Whether this model has the `NL` noise-blanker level command.
    public var supportsNoiseBlankerLevel: Bool {
        guard let model = receiverSettingsModel else { return false }
        return Self.noiseBlankerLevelModels.contains(model)
    }

    private static let noiseBlankerLevelModels: Set<YaesuReceiverSettingsModel> = [
        .ft710, .ft891, .ft991, .ft991a, .ftdx10, .ftdx101d, .ftdx101mp, .ftx1,
    ]

    /// Sets the noise-blanker depth on the main receiver with `NL0nnn;`.
    ///
    /// The blanker's on/off state is not changed; use
    /// ``setNoiseBlanker(_:)`` for that.
    ///
    /// ```swift
    /// if await yaesu.supportsNoiseBlankerLevel {
    ///     try await yaesu.setNoiseBlankerLevel(5)   // NL0005;
    /// }
    /// ```
    /// - Parameter step: Depth, 0 ... 10.
    /// - Throws: `RigError.unsupportedOperation` on models without `NL`,
    ///   `RigError.invalidParameter` outside 0 ... 10 (nothing is sent), or
    ///   a transport error.
    public func setNoiseBlankerLevel(_ step: Int) async throws {
        guard supportsNoiseBlankerLevel else {
            throw RigError.unsupportedOperation("NL noise-blanker level is not mapped for this Yaesu model")
        }
        guard (0...10).contains(step) else {
            throw RigError.invalidParameter("Noise-blanker level must be 0 ... 10")
        }
        try await withCATTransaction {
            try await sendSetCommand(String(format: "NL0%03d", step))
        }
    }

    /// Reads the main receiver's noise-blanker depth with `NL0;`.
    ///
    /// ```swift
    /// let depth = try await yaesu.noiseBlankerLevel()   // 0 ... 10
    /// ```
    /// - Returns: Depth, 0 ... 10.
    /// - Throws: `RigError.unsupportedOperation` on models without `NL`,
    ///   `RigError.invalidResponse` for a malformed reply, or a transport
    ///   error.
    public func noiseBlankerLevel() async throws -> Int {
        guard supportsNoiseBlankerLevel else {
            throw RigError.unsupportedOperation("NL noise-blanker level is not mapped for this Yaesu model")
        }
        return try await withCATTransaction {
            try await sendCommand("NL0")
            let reply = try await receiveResponse()
            let digits = reply.dropFirst(3)
            guard reply.hasPrefix("NL0"), digits.count == 3,
                  digits.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let step = Int(digits), (0...10).contains(step) else {
                throw RigError.invalidResponse
            }
            return step
        }
    }

    /// Hamlib RIG_LEVEL_NB value -> `NL` step, per the model's backend
    /// (see the top of this file). Rejects values outside the 0 ... 10
    /// level_gran before I/O, as Hamlib's `check_level_param` does
    /// (`misc.c:1162`).
    func noiseBlankerStep(hamlibValue value: Double) throws -> Int {
        guard value.isFinite, (0...10).contains(value) else {
            throw RigError.invalidParameter("NB must be 0 ... 10")
        }
        if receiverSettingsModel == .ftx1 { return min(10, Int(value * 10)) }
        return Int(value)
    }

    /// `NL` step -> Hamlib RIG_LEVEL_NB value, per the model's backend.
    func hamlibNoiseBlankerValue(step: Int) -> Double {
        receiverSettingsModel == .ftx1 ? Double(step) / 10 : Double(step)
    }
}
