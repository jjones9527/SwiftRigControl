import Foundation

// MARK: - Hamlib radio parameters (icom_set_parm / icom_get_parm)
//
// Hamlib looks each parameter up in the backend's `extcmds` table and runs
// `icom_set_cmd` / `icom_get_cmd` (icom.c:3392-3555): the frame is the
// command, the subcommand and its extension bytes, then the value as BCD.
// Addresses are generated into IcomParameterManifest.swift by
// Scripts/generate-icom-parameter-manifest.py, already restricted to the
// parameters each model's has_get_parm / has_set_parm declare.
//
//   BEEP, AFIF*      1 byte BCD, any non-zero read is 1
//   SCREENSAVER, KEYERTYPE  1 byte BCD integer
//   BACKLIGHT        2 byte BCD, floor(v * 255); read as raw / 255
//   TIME             2 byte BCD hhmm (3 bytes hhmmss on the IC-R75);
//                    read as seconds since midnight
//   APO              IC-R75 only: 2 byte BCD hhmm, in minutes
//
// The IC-746PRO/IC-7400 and IC-R75 implement parameters in their own functions
// (ic746.c, icr75.c). Divergence: ic746_set_parm sends an uninitialised byte
// and only the first value byte; we write the layout ic746_get_parm reads.
//
// Deliberately not ported: ANN (Hamlib sends its enum value where CI-V
// expects the 00/01/02 announce selector) and BANDSELECT (string result).
// Hamlib types KEYLIGHT as a float yet its Icom rows are 1-byte Booleans, so
// Hamlib's setter reinterprets float bits as an integer. Here it is 0 or 1.

extension IcomCIVProtocol: SupportsHamlibParameters {

    /// The Hamlib parameters this model can read and write.
    ///
    /// - Parameter model: The radio's full catalog name.
    public func supportedParameters(model: String) async -> (readable: Set<HamlibParameter>, writable: Set<HamlibParameter>) {
        let entries = IcomParameterManifest.entries(for: radioModel)
        return (Set(entries.filter(\.readable).map(\.parameter)),
                Set(entries.filter(\.writable).map(\.parameter)))
    }

    /// Writes a radio parameter (Hamlib `set_parm`).
    ///
    /// - Parameters:
    ///   - parameter: The parameter to change.
    ///   - value: The value in Hamlib's unit for that parameter.
    /// - Throws: ``RigError`` if unsupported, out of range or rejected.
    public func setParameter(_ parameter: HamlibParameter, value: Double) async throws {
        let entry = try manifestEntry(parameter, writing: true)
        try await withCATTransaction {
            let data = [entry.subcommand] + entry.ext + Self.encodeParameter(value, entry: entry)
            try await sendFrame(CIVFrame(to: civAddress, command: [entry.command], data: data))
            guard try await receiveFrame().isAck else {
                throw RigError.commandFailed("Radio rejected \(parameter.rawValue)")
            }
        }
    }

    /// Reads a radio parameter (Hamlib `get_parm`).
    ///
    /// - Parameter parameter: The parameter to read.
    /// - Returns: The value in Hamlib's unit for that parameter.
    /// - Throws: ``RigError`` if unsupported or the reply is invalid.
    public func parameter(_ parameter: HamlibParameter) async throws -> Double {
        let entry = try manifestEntry(parameter, writing: false)
        return try await withCATTransaction {
            let prefix = [entry.subcommand] + entry.ext
            try await sendFrame(CIVFrame(to: civAddress, command: [entry.command], data: prefix))
            let response = try await receiveFrame()
            // `CIVFrame.parse` keeps the subcommand with the command for `14`
            // (IC-7760 backlight) but with the data for `1A`; compare both together.
            let body = response.command + response.data
            let address = [entry.command] + prefix
            guard body.count == address.count + entry.length, body.starts(with: address) else {
                throw RigError.invalidResponse
            }
            return try Self.decodeParameter(Array(body.dropFirst(address.count)), entry: entry)
        }
    }

    private func manifestEntry(_ parameter: HamlibParameter, writing: Bool) throws -> IcomParameterManifest.Entry {
        guard let entry = IcomParameterManifest.entries(for: radioModel).first(where: { $0.parameter == parameter }),
              writing ? entry.writable : entry.readable else {
            throw RigError.unsupportedOperation("\(parameter.rawValue) is not available on \(radioModel.rawValue)")
        }
        return entry
    }

    static func encodeParameter(_ value: Double, entry: IcomParameterManifest.Entry) -> [UInt8] {
        let digits = entry.length * 2
        switch entry.kind {
        case .bool, .integer: return encodeBCD(Int(value), digits: digits)
        case .level: return encodeBCD(Int(value * 255), digits: digits)   // icom.c: (int)(val.f * 255.0)
        case .time:
            let seconds = Int(value)
            let hoursMinutes = seconds / 3600 * 100 + seconds / 60 % 60
            return encodeBCD(entry.length == 3 ? hoursMinutes * 100 + seconds % 60 : hoursMinutes, digits: digits)
        case .minutes:
            let minutes = Int(value)
            return encodeBCD(minutes / 60 * 100 + minutes % 60, digits: digits)
        }
    }

    static func decodeParameter(_ bytes: [UInt8], entry: IcomParameterManifest.Entry) throws -> Double {
        switch entry.kind {
        case .bool: return try decodeBCD(bytes) == 0 ? 0 : 1
        case .integer: return Double(try decodeBCD(bytes))
        case .level:
            let raw = try decodeBCD(bytes)
            guard raw <= 255 else { throw RigError.invalidResponse }
            return Double(raw) / 255
        case .time, .minutes:
            guard bytes.count == entry.length else { throw RigError.invalidResponse }
            let fields = try bytes.map { try decodeBCD([$0]) }
            let seconds = fields.count > 2 ? fields[2] : 0
            guard fields[0] < 24, fields[1] < 60, seconds < 60 else { throw RigError.invalidResponse }
            let minutes = fields[0] * 60 + fields[1]
            return Double(entry.kind == .minutes ? minutes : minutes * 60 + seconds)
        }
    }
}
