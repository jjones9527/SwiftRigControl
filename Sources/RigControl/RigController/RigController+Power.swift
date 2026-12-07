import Foundation

// MARK: - Power Control

extension RigController {

    /// Sets the RF power level.
    ///
    /// The interpretation of `level` depends on the radio. Check
    /// ``RigCapabilities/powerUnits``:
    ///
    /// - ``PowerUnits/percentage`` (Icom, Xiegu) — `level` is 0–100,
    ///   a percentage of the radio's rated output, whatever its
    ///   wattage: 50 is 5 W on a 10 W IC-705 and 100 W on a 200 W
    ///   IC-7851.
    /// - ``PowerUnits/watts(max:)`` (every other radio) — `level` is
    ///   integer watts, 0 through ``RigCapabilities/maxPower``.
    ///
    /// Out-of-range values raise ``RigError/invalidParameter(_:)``.
    ///
    /// - Parameter level: Power level in the radio's native units.
    /// - Throws:
    ///   - ``RigError/notConnected`` if not connected.
    ///   - ``RigError/unsupportedOperation(_:)`` if the radio does
    ///     not support power control.
    ///   - ``RigError/invalidParameter(_:)`` if `level` is outside
    ///     `0...100` (percentage) or `0...maxPower` (watts).
    ///
    /// - Example:
    /// ```swift
    /// // Always check capabilities.powerUnits to know the unit:
    /// switch rig.capabilities.powerUnits {
    /// case .percentage:        try await rig.setPower(50)       // 50%
    /// case .watts(let max):    try await rig.setPower(max / 2)  // watts
    /// }
    /// ```
    public func setPower(_ level: Int) async throws {
        guard connected else {
            throw RigError.notConnected
        }

        guard radio.capabilities.powerControl else {
            throw RigError.unsupportedOperation("Power control not supported by \(radio.fullName)")
        }

        // Through v1.3.1 the limit was maxPower for every radio, so a
        // 10 W IC-705 refused anything above 10%.
        let upperBound: Int
        switch radio.capabilities.powerUnits {
        case .percentage: upperBound = 100
        case .watts: upperBound = radio.capabilities.maxPower
        }
        guard level >= 0 && level <= upperBound else {
            throw RigError.invalidParameter("Power must be between 0 and \(upperBound)")
        }

        let p = try requireTrait((any SupportsPower).self, named: "Power control")
        try await p.setPower(level)
        emit(.powerChanged(level))
    }

    // rigctld uses this optional path when a radio's attached hardware
    // determines its power scale. The public integer-watt API is unchanged.
    func setDynamicPowerFraction(_ fraction: Double) async throws -> Bool {
        guard connected else { throw RigError.notConnected }
        guard let yaesu = proto as? YaesuCATProtocol,
              let level = try await yaesu.setDynamicPowerFraction(fraction) else { return false }
        emit(.powerChanged(level))
        return true
    }

    /// Hamlib's `RFPOWER` get on the FT-817, FT-857 and FT-897 is the TX power meter
    /// (`ft817.c:1192`, `ft857.c:992`, `ft897.c:1000`); nil on every other radio.
    func portableMeterRFPowerLevel() async throws -> Double? {
        guard connected else { throw RigError.notConnected }
        guard let portable = proto as? YaesuPortableCAT else { return nil }
        return try await portable.hamlibRFPowerLevel()
    }

    func dynamicPowerFraction() async throws -> Double? {
        guard connected else { throw RigError.notConnected }
        guard let yaesu = proto as? YaesuCATProtocol else { return nil }
        return try await yaesu.dynamicPowerFraction()
    }

    /// Deprecated. Use ``setPower(_:)`` with the new `level`
    /// argument label.
    ///
    /// Most callers used unlabeled `rig.setPower(50)` and are
    /// unaffected by the rename. Only callers who wrote
    /// `rig.setPower(watts: 50)` need to update — to
    /// `rig.setPower(50)` or `rig.setPower(level: 50)`. The
    /// parameter was renamed from `watts` to `level` because the
    /// unit depends on the radio (watts for most, percentage for
    /// Icom — see ``setPower(_:)`` doc).
    @available(*, deprecated, renamed: "setPower(_:)",
               message: "The parameter was renamed from 'watts' to 'level'; the unit depends on RigCapabilities.powerUnits (watts vs. percentage). Use setPower(_:) instead.")
    public func setPower(watts: Int) async throws {
        try await setPower(watts)
    }

    /// Gets the current RF power level.
    ///
    /// The returned value is in the radio's native units — see
    /// ``RigCapabilities/powerUnits`` and ``setPower(_:)`` for the
    /// interpretation.
    ///
    /// - Returns: Power level in the radio's native units.
    /// - Throws: ``RigError`` if operation fails.
    public func power() async throws -> Int {
        guard connected else {
            throw RigError.notConnected
        }
        let p = try requireTrait((any SupportsPower).self, named: "Power control")
        return try await p.getPower()
    }
}
