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
    /// - Note: Hamlib's per-model RFPOWER minimum (`check_level_param`,
    ///   e.g. 0.05 of full scale on Kenwood and most Yaesu newcat radios) is
    ///   not applied here; any value in range is sent. The rigctld bridge's
    ///   `L RFPOWER` and ``setLevel(_:value:)`` with `.rfPower` apply it.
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
        if let elecraft = proto as? ElecraftProtocol {
            // K4 nominal 10 W / 110 W scale (Hamlib d5b95d29e); K3/KX
            // PCnnnr over k3_get_maxpower (k3.c:2673-2676).
            var level = try await elecraft.setK4PowerFraction(fraction)
            if level == nil { level = try await elecraft.setK3PowerFraction(fraction) }
            guard let level else { return false }
            emit(.powerChanged(level))
            return true
        }
        guard let yaesu = proto as? YaesuCATProtocol,
              let level = try await yaesu.setDynamicPowerFraction(fraction) else { return false }
        emit(.powerChanged(level))
        return true
    }

    func dynamicPowerFraction() async throws -> Double? {
        guard connected else { throw RigError.notConnected }
        if let elecraft = proto as? ElecraftProtocol {
            if let fraction = try await elecraft.k4PowerFraction() { return fraction }
            return try await elecraft.k3PowerFraction()
        }
        guard let yaesu = proto as? YaesuCATProtocol else { return nil }
        return try await yaesu.dynamicPowerFraction()
    }

    /// Full-scale watts for rigctld `power2mW` / `mW2power` when the attached
    /// hardware sets it (the FTX-1 head, the K4 PA); nil means the catalog
    /// `maxPower`.
    func dynamicPowerScaleWatts() async throws -> Double? {
        guard connected else { throw RigError.notConnected }
        if let elecraft = proto as? ElecraftProtocol { return try await elecraft.k4PowerScaleWatts() }
        guard let yaesu = proto as? YaesuCATProtocol else { return nil }
        return try await yaesu.dynamicPowerScaleWatts()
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
