import Foundation

// MARK: - Hamlib radio parameters (tmd710_set_parm / tmd710_get_parm)
//
// Hamlib tmd710.c:2819-2926 (TMD710_PARMS = BACKLIGHT | BEEP | APO, both the
// TM-D710 and TM-V71 entries). Each is one field of the 42-field `MU` menu
// record, read whole, changed, and written back (tmd710_pull_mu /
// tmd710_push_mu):
//
//   BEEP       field 1  (`beep`): set `value != 0`, read 0/1.
//   BACKLIGHT  field 26 (`brightness_level`, 0-8): set `Int(v * 8)` for
//              0 <= v <= 1, read `level / 8`.
//   APO        field 37 (`auto_power_off`): 0 off, 1 = 30, 2 = 60, 3 = 90,
//              4 = 120, 5 = 180 minutes. Set: > 120 -> 5, > 90 -> 4,
//              > 60 -> 3, > 30 -> 2, > 0 -> 1, else 0. Read: 180 for 5, else
//              index * 30.
// The record's validation (field count, widths, hex key fields) is shared with
// the function toggles; the other 39 fields are written back untouched.
// Hamlib reads APO indices above 5 as index * 30 without checking; they are
// rejected here.

extension TMFamilyCAT: SupportsHamlibParameters {

    private static let apoIndex = 36
    private static let backlightIndex = 25
    private static let beepIndex = 0

    /// The Hamlib parameters this model can read and write.
    ///
    /// - Parameter model: The radio's full catalog name.
    public func supportedParameters(model: String) async -> (readable: Set<HamlibParameter>, writable: Set<HamlibParameter>) {
        let all: Set<HamlibParameter> = [.autoPowerOff, .backlight, .beep]
        return (all, all)
    }

    /// Writes a radio parameter (Hamlib `set_parm`).
    ///
    /// - Parameters:
    ///   - parameter: The parameter to change.
    ///   - value: The value in Hamlib's unit for that parameter.
    /// - Throws: ``RigError`` if unsupported, out of range or rejected.
    public func setParameter(_ parameter: HamlibParameter, value: Double) async throws {
        try await withCATTransaction {
            var fields = try await readRepeaterMenu()
            switch parameter {
            case .beep:
                fields[Self.beepIndex] = value != 0 ? "1" : "0"
            case .backlight:
                guard (0...1).contains(value) else { throw RigError.invalidParameter("BACKLIGHT must be 0 ... 1") }
                fields[Self.backlightIndex] = String(Int(value * 8))
            case .autoPowerOff:
                let minutes = Int(value)
                let index = minutes > 120 ? 5 : minutes > 90 ? 4 : minutes > 60 ? 3 : minutes > 30 ? 2 : minutes > 0 ? 1 : 0
                fields[Self.apoIndex] = String(index)
            default:
                throw RigError.unsupportedOperation("\(parameter.rawValue) is not a TM-family parameter")
            }
            try await sendCommand("MU " + fields.joined(separator: ","))
            // Hamlib parses the 42-field reply and fails otherwise (tmd710_scan_mu).
            _ = try await receiveMenuRecord()
        }
    }

    /// Reads a radio parameter (Hamlib `get_parm`).
    ///
    /// - Parameter parameter: The parameter to read.
    /// - Returns: The value in Hamlib's unit for that parameter.
    /// - Throws: ``RigError`` if unsupported or the reply is invalid.
    public func parameter(_ parameter: HamlibParameter) async throws -> Double {
        try await withCATTransaction {
            let fields = try await readRepeaterMenu()
            switch parameter {
            case .beep:
                guard let beep = Int(fields[Self.beepIndex]) else { throw RigError.invalidResponse }
                return beep != 0 ? 1 : 0
            case .backlight:
                guard let level = Int(fields[Self.backlightIndex]), level <= 8 else { throw RigError.invalidResponse }
                return Double(level) / 8
            case .autoPowerOff:
                guard let index = Int(fields[Self.apoIndex]), index <= 5 else { throw RigError.invalidResponse }
                return index == 5 ? 180 : Double(index * 30)
            default:
                throw RigError.unsupportedOperation("\(parameter.rawValue) is not a TM-family parameter")
            }
        }
    }
}
