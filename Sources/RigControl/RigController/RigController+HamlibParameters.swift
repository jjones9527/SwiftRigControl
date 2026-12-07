import Foundation

extension RigController {

    /// Parameters this radio can read through ``parameter(_:)``.
    public var readableParameters: Set<HamlibParameter> {
        get async {
            guard let p = proto as? any SupportsHamlibParameters else { return [] }
            return await p.supportedParameters(model: radio.fullName).readable
        }
    }

    /// Parameters this radio can write through ``setParameter(_:value:)``.
    public var writableParameters: Set<HamlibParameter> {
        get async {
            guard let p = proto as? any SupportsHamlibParameters else { return [] }
            return await p.supportedParameters(model: radio.fullName).writable
        }
    }

    /// Writes a radio parameter in Hamlib's units.
    ///
    /// ```swift
    /// try await rig.setParameter(.beep, value: 0)
    /// ```
    /// - Throws: `RigError.unsupportedOperation` before any I/O when the radio
    ///   does not provide the parameter; `RigError.invalidParameter` for a
    ///   value outside ``HamlibParameter``'s range; or a protocol error.
    public func setParameter(_ parameter: HamlibParameter, value: Double) async throws {
        guard connected else { throw RigError.notConnected }
        guard await writableParameters.contains(parameter), let p = proto as? any SupportsHamlibParameters else {
            throw RigError.unsupportedOperation("\(parameter.rawValue) is not settable on \(radio.fullName)")
        }
        guard value.isFinite, parameter.validRange.contains(value),
              !parameter.isInteger || value.rounded() == value else {
            throw RigError.invalidParameter("\(parameter.rawValue) must be \(parameter.validRange.lowerBound) ... \(parameter.validRange.upperBound)")
        }
        try await p.setParameter(parameter, value: value)
    }

    /// Reads a radio parameter in Hamlib's units.
    /// - Throws: `RigError.unsupportedOperation` before any I/O when the radio
    ///   does not provide the parameter, or a protocol error.
    public func parameter(_ parameter: HamlibParameter) async throws -> Double {
        guard connected else { throw RigError.notConnected }
        guard await readableParameters.contains(parameter), let p = proto as? any SupportsHamlibParameters else {
            throw RigError.unsupportedOperation("\(parameter.rawValue) is not readable on \(radio.fullName)")
        }
        return try await p.parameter(parameter)
    }
}
