import Foundation

// Dummy radio: signal strength, TX meters and failure/meter simulation hooks.

extension DummyCATProtocol {

    // MARK: - Signal strength

    public func getSignalStrength() async throws -> SignalStrength {
        try requireConnected()
        // 0-241 raw range; same encoding used elsewhere in the library.
        let sUnits = min(sMeterRaw / 24, 9)
        let overS9 = sUnits >= 9 ? min((sMeterRaw - 216) / 4, 60) : 0
        return SignalStrength(sUnits: sUnits, overS9: overS9, raw: sMeterRaw)
    }

    /// Test/preview helper — sets the simulated S-meter reading.
    /// Has no analogue on real radios; not part of `CATProtocol`.
    public func simulateSignalStrength(raw: Int) {
        sMeterRaw = max(0, min(raw, 241))
    }

    /// Test/preview helper — when set, every operation throws this
    /// error instead of returning normally. Pass `nil` to clear.
    /// Use to simulate "the radio went away" for connection-health
    /// and reconnect tests. Not part of `CATProtocol`.
    public func simulateFailure(_ error: RigError?) {
        injectedFailure = error
    }

    /// Test/preview helper — sets the simulated raw value the
    /// dummy will return on the next read of the specified TX
    /// meter. Has no analogue on real radios; not part of
    /// `CATProtocol`.
    public func simulateMeter(_ kind: MeterReading.Kind, raw: Int) {
        meterRaw[kind] = max(0, min(raw, 255))
    }

    // MARK: - TX meters

    public func getRFPowerOut() async throws -> MeterReading {
        try requireConnected()
        return MeterReading.decode(kind: .rfPower, raw: meterRaw[.rfPower] ?? 0)
    }

    public func getSWR() async throws -> MeterReading {
        try requireConnected()
        return MeterReading.decode(kind: .swr, raw: meterRaw[.swr] ?? 0)
    }

    public func getALC() async throws -> MeterReading {
        try requireConnected()
        return MeterReading.decode(kind: .alc, raw: meterRaw[.alc] ?? 0)
    }

    public func getComp() async throws -> MeterReading {
        try requireConnected()
        return MeterReading.decode(kind: .comp, raw: meterRaw[.comp] ?? 0)
    }

    public func getVoltage() async throws -> MeterReading {
        try requireConnected()
        return MeterReading.decode(kind: .voltage, raw: meterRaw[.voltage] ?? 0)
    }

    public func getCurrent() async throws -> MeterReading {
        try requireConnected()
        return MeterReading.decode(kind: .current, raw: meterRaw[.current] ?? 0)
    }
}
