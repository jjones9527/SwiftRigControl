import Foundation

// MARK: - Hamlib radio parameters (th_set_parm / th_get_parm)
//
// Hamlib th.c:1008-1115 for the TH-F6A and TH-F7E (thf6a.c:142, thf7.c:136
// declare APO, BEEP and BACKLIGHT):
//   BEEP       `BEP n`; read as reply[4] != '0'
//   BACKLIGHT  `LMP n` (lamp on/off): set on for any value > 0, read as 1.0 or 0
//   APO        `APO n`, n = 0 off, 1 = 30 min, 2 = 60 min. Set: > 30 -> 2,
//              > 0 -> 1, else 0. Read: digit * 30.
// Hamlib reads the status byte without validating it; replies other than a
// digit (APO: 0-2) are rejected here.

extension THFamilyCAT: SupportsHamlibParameters {

    /// The Hamlib parameters this model can read and write.
    ///
    /// - Parameter model: The radio's full catalog name.
    public func supportedParameters(model: String) async -> (readable: Set<HamlibParameter>, writable: Set<HamlibParameter>) {
        let supported: Set<HamlibParameter> = ["Kenwood TH-F6A", "Kenwood TH-F7E"].contains(model)
            ? [.autoPowerOff, .beep, .backlight] : []
        return (supported, supported)
    }

    /// Writes a radio parameter (Hamlib `set_parm`).
    ///
    /// - Parameters:
    ///   - parameter: The parameter to change.
    ///   - value: The value in Hamlib's unit for that parameter.
    /// - Throws: ``RigError`` if unsupported, out of range or rejected.
    public func setParameter(_ parameter: HamlibParameter, value: Double) async throws {
        let command: String
        switch parameter {
        case .beep: command = "BEP " + (value != 0 ? "1" : "0")
        case .backlight: command = "LMP " + (value > 0 ? "1" : "0")
        case .autoPowerOff: command = "APO " + (value > 30 ? "2" : value > 0 ? "1" : "0")
        default: throw RigError.unsupportedOperation("\(parameter.rawValue) is not a TH-F parameter")
        }
        try await withCATTransaction {
            try await sendCommand(command)
            let reply = try await readReplyFrame() // "OK" or the echo: a set ack, unchecked
            guard reply == command || reply == "OK" else {
                throw RigError.commandFailed("Radio did not accept \(command) (replied \(reply))")
            }
        }
    }

    /// Reads a radio parameter (Hamlib `get_parm`).
    ///
    /// - Parameter parameter: The parameter to read.
    /// - Returns: The value in Hamlib's unit for that parameter.
    /// - Throws: ``RigError`` if unsupported or the reply is invalid.
    public func parameter(_ parameter: HamlibParameter) async throws -> Double {
        let prefix: String
        switch parameter {
        case .beep: prefix = "BEP"
        case .backlight: prefix = "LMP"
        case .autoPowerOff: prefix = "APO"
        default: throw RigError.unsupportedOperation("\(parameter.rawValue) is not a TH-F parameter")
        }
        return try await withCATTransaction {
            try await sendCommand(prefix)
            let reply = Array(try await receiveResponse())
            guard reply.count == 5, String(reply[0..<4]) == prefix + " ", let digit = reply[4].wholeNumberValue else {
                throw RigError.invalidResponse
            }
            switch parameter {
            case .autoPowerOff:
                guard digit <= 2 else { throw RigError.invalidResponse }
                return Double(digit * 30)
            case .beep: return digit == 0 ? 0 : 1
            default: return digit == 0 ? 0 : 1
            }
        }
    }
}
