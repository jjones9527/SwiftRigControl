import Foundation

extension RigController {

    /// Levels this radio can read through ``level(_:)``: those its Hamlib
    /// backend declares (`has_get_level`) and its protocol family encodes.
    public var readableHamlibLevels: Set<HamlibLevel> {
        get async {
            guard let levels = proto as? any SupportsHamlibLevels else { return [] }
            let declared = HamlibLevelManifest.entries[radio.fullName]?.get ?? []
            return declared.intersection(await levels.readableHamlibLevels(model: radio.fullName))
        }
    }

    /// Levels this radio can write through ``setLevel(_:value:)``.
    public var writableHamlibLevels: Set<HamlibLevel> {
        get async {
            guard let levels = proto as? any SupportsHamlibLevels else { return [] }
            let declared = HamlibLevelManifest.entries[radio.fullName]?.set ?? []
            return declared.intersection(await levels.writableHamlibLevels(model: radio.fullName))
        }
    }

    /// Writes a level in Hamlib's units.
    ///
    /// ```swift
    /// try await rig.setLevel(.voxDelay, value: 5)   // 0.5 s
    /// ```
    /// - Parameters:
    ///   - level: The level.
    ///   - value: The value in the level's Hamlib unit (``HamlibLevel/unit``).
    /// `.rfPower` is also checked against Hamlib's per-model RFPOWER range
    /// (`check_level_param`, `misc.c:1131`): on the Kenwood, K2 and Yaesu
    /// newcat models whose Hamlib set path checks it, a fraction below the
    /// model's minimum (0.05 on most) is refused, as rigctld refuses it.
    /// ``setPower(_:)`` takes watts or percent and does not apply that
    /// minimum.
    ///
    /// - Throws: `RigError.unsupportedOperation` before any I/O when the radio
    ///   does not provide the level; `RigError.invalidParameter` for an
    ///   out-of-range value; or a protocol error.
    public func setLevel(_ level: HamlibLevel, value: Double) async throws {
        guard connected else { throw RigError.notConnected }
        if level == .rfPower {
            try HamlibRFPowerLimit.check(value, model: radio.fullName)
        }
        guard await writableHamlibLevels.contains(level), let levels = proto as? any SupportsHamlibLevels else {
            throw RigError.unsupportedOperation("\(level.rawValue) is not settable on \(radio.fullName)")
        }
        guard value.isFinite, (-1_000_000_000...1_000_000_000).contains(value) else {
            throw RigError.invalidParameter("\(level.rawValue) must be a finite, representable number")
        }
        if await levels.hamlibLevelUnit(level, model: radio.fullName) == .normalized, !(0...1).contains(value) {
            throw RigError.invalidParameter("\(level.rawValue) must be 0.0 ... 1.0")
        }
        try await levels.setHamlibLevel(level, value: value, model: radio.fullName)
    }

    /// The unit `level` takes on this radio. Usually ``HamlibLevel/unit``;
    /// the IC-R75's `PBT_IN` and `PBT_OUT` are Hz, as in Hamlib
    /// (`icom.c:3767-3771` at 814b01163).
    ///
    /// ```swift
    /// if await rig.hamlibLevelUnit(.pbtInner) == .normalized {
    ///     try await rig.setLevel(.pbtInner, value: 0.5)
    /// } else {
    ///     try await rig.setLevel(.pbtInner, value: -150)   // Hz
    /// }
    /// ```
    /// - Parameter level: The level.
    /// - Returns: The unit ``setLevel(_:value:)`` and ``level(_:)`` use.
    public func hamlibLevelUnit(_ level: HamlibLevel) async -> HamlibLevel.Unit {
        guard let levels = proto as? any SupportsHamlibLevels else { return level.unit }
        return await levels.hamlibLevelUnit(level, model: radio.fullName)
    }

    /// Reads a level in Hamlib's units.
    /// - Parameter level: The level.
    /// - Returns: The value in the level's Hamlib unit.
    /// - Throws: `RigError.unsupportedOperation` before any I/O when the radio
    ///   does not provide the level, or a protocol error.
    public func level(_ level: HamlibLevel) async throws -> Double {
        guard connected else { throw RigError.notConnected }
        guard await readableHamlibLevels.contains(level), let levels = proto as? any SupportsHamlibLevels else {
            throw RigError.unsupportedOperation("\(level.rawValue) is not readable on \(radio.fullName)")
        }
        return try await levels.hamlibLevel(level, model: radio.fullName)
    }
}
