import Foundation

// Satellite Doppler tracking on top of the public frequency API.
//
// Why two `setFrequency` calls and not one transaction: they are what every
// backend already gets right, including the Icom select-operate-restore
// (IcomCIVProtocol+VFORestore) that leaves the operator's band selected.
// On the IC-9700 (Main receive, Sub transmit, Main selected) one update is
// `07 D0`, `05 rx`, `07 D1`, `05 tx`, `07 D0`. In satellite mode the radio
// NAKs `0x25` (`icom_satmode_fix`, `icom.c:1040-1056`, Hamlib `ba5c3640c`),
// which `.main` / `.sub` never use. Hamlib routes the satellite-mode
// transmitter to Sub (`icom_tx_vfo`, `icom.c:3070-3077`; `RIG_VFO_TX` is
// Sub in satmode, `icom.c:6024-6027`).
//
// IC-9100 / IC-910H: their VFO cases are A / B on the selected band outside
// satellite mode (always, on the IC-910H, as Hamlib; IcomCIVProtocol+DualVFO
// and +SatelliteMode), so `setFrequency(_, vfo: .sub)` would retune the
// selected band's VFO B. A Main / Sub routing writes each band's dial with an
// explicit band select instead (`07 D0`, `05 rx`, `07 D1`, `05 tx`, `07 D0`
// for Main receive), the IC-9700's frames, in or out of satellite mode. Until
// this change both radios sent `07 00`, `05 rx`, `07 01`, `05 tx`, `07 00`:
// both frequencies on one band.
//
// Nothing here keys the radio or reads PTT, so updates can run during a
// full-duplex transmission.

extension RigController {

    /// The routing ``applyDopplerCorrection(_:routing:)`` uses when none is
    /// given: ``SatelliteVFORouting/mainReceiveSubTransmit`` on radios with a
    /// dual receiver, ``SatelliteVFORouting/splitAB`` on radios with VFO B and
    /// split.
    ///
    /// - Returns: The default routing for this radio.
    /// - Throws: ``RigError/unsupportedOperation(_:)`` when the radio cannot
    ///   address a second VFO or band.
    public func defaultSatelliteRouting() throws -> SatelliteVFORouting {
        let caps = capabilities
        if caps.hasDualReceiver { return .mainReceiveSubTransmit }
        if caps.hasVFOB && caps.hasSplit { return .splitAB }
        throw RigError.unsupportedOperation(
            "\(radio.fullName) cannot address separate receive and transmit VFOs")
    }

    /// Puts the radio into the state in which its transmitter follows the
    /// routing's transmit VFO: satellite mode for a Main/Sub routing on radios
    /// that have it (IC-9700, IC-9100, IC-910H), split otherwise.
    ///
    /// Call it once before tracking; ``applyDopplerCorrection(_:routing:)``
    /// does not change modes. Entering satellite mode is a radio-wide change
    /// (the IC-9700 rearranges its bands), so this is a separate step the app
    /// chooses to take. It does not key the radio.
    ///
    /// ```swift
    /// try await rig.prepareSatelliteOperation()   // IC-9700: 16 5A 01
    /// ```
    ///
    /// - Parameter routing: The routing to prepare for; `nil` uses
    ///   ``defaultSatelliteRouting()``.
    /// - Throws: ``RigError/unsupportedOperation(_:)`` when the radio cannot
    ///   address the routing's VFOs or has neither satellite mode nor split;
    ///   ``RigError/notConnected`` and transport errors as for
    ///   ``setFunction(_:enabled:)`` and ``setSplit(_:)``.
    public func prepareSatelliteOperation(routing: SatelliteVFORouting? = nil) async throws {
        guard connected else { throw RigError.notConnected }
        let routing = try resolvedSatelliteRouting(routing)
        let mainSub = Set([routing.receive, routing.transmit]) == [.main, .sub]
        if mainSub && capabilities.supportedFunctions.contains(.satelliteMode) {
            try await setFunction(.satelliteMode, enabled: true)
        } else {
            try await setSplit(true)
        }
    }

    /// Tunes the receive VFO to a correction's receive frequency and the
    /// transmit VFO to its transmit frequency.
    ///
    /// The receive side is written first. Each write goes through
    /// ``setFrequency(_:vfo:)``, so on radios that reach a VFO by selecting it
    /// the previously selected VFO or band is selected again afterwards. On
    /// the IC-9700 with the default routing the frames are `07 D0`,
    /// `05 <rx>`, `07 D1`, `05 <tx>`, `07 D0`. The IC-9100 and IC-910H, whose
    /// VFO cases are A / B on the selected band, get the same frames: a Main /
    /// Sub routing writes each band's dial with a band select there.
    ///
    /// The two writes are separate CAT transactions, not one atomic step. The
    /// call checks for cancellation before each write: cancelled between
    /// them, it throws `CancellationError` with only the receive side
    /// retuned. It never keys the radio, and does not turn split or
    /// satellite mode on (see ``prepareSatelliteOperation(routing:)``).
    ///
    /// ```swift
    /// let pair = SatelliteFrequencyPair(uplink: 145_850_000, downlink: 436_795_000)
    /// let correction = try DopplerCorrection(nominal: pair, rangeRate: -6_200)
    /// try await rig.applyDopplerCorrection(correction)
    /// // Main 436.804033 MHz, Sub 145.846984 MHz
    /// ```
    ///
    /// - Parameters:
    ///   - correction: The frequencies to set.
    ///   - routing: Which VFOs receive and transmit; `nil` uses
    ///     ``defaultSatelliteRouting()``.
    /// - Throws: ``RigError/unsupportedOperation(_:)`` when the radio cannot
    ///   address the routing's VFOs, ``RigError/invalidParameter(_:)`` when
    ///   both sides name the same VFO, `CancellationError`, and the errors of
    ///   ``setFrequency(_:vfo:)``.
    public func applyDopplerCorrection(
        _ correction: DopplerCorrection, routing: SatelliteVFORouting? = nil
    ) async throws {
        try await setSatelliteFrequencies(
            receive: correction.receiveFrequency, transmit: correction.transmitFrequency,
            routing: routing)
    }

    /// Tunes the receive and transmit VFOs to explicit dial frequencies, as
    /// ``applyDopplerCorrection(_:routing:)`` does.
    ///
    /// ```swift
    /// try await rig.setSatelliteFrequencies(receive: 436_804_033, transmit: 145_846_984)
    /// ```
    ///
    /// - Parameters:
    ///   - receive: Receive dial frequency in hertz.
    ///   - transmit: Transmit dial frequency in hertz.
    ///   - routing: Which VFOs receive and transmit; `nil` uses
    ///     ``defaultSatelliteRouting()``.
    /// - Throws: As ``applyDopplerCorrection(_:routing:)``.
    public func setSatelliteFrequencies(
        receive: UInt64, transmit: UInt64, routing: SatelliteVFORouting? = nil
    ) async throws {
        guard connected else { throw RigError.notConnected }
        let routing = try resolvedSatelliteRouting(routing)
        if let icom = proto as? IcomCIVProtocol,
           IcomCIVProtocol.bandSeparateFromVFOModels.contains(icom.radioModel),
           let receiveBand = Self.band(of: routing.receive), let transmitBand = Self.band(of: routing.transmit) {
            try Task.checkCancellation()
            try await icom.setFrequency(receive, onBand: receiveBand, thenSelect: nil)
            await invalidateFrequencyCache()
            try Task.checkCancellation()
            try await icom.setFrequency(transmit, onBand: transmitBand, thenSelect: receiveBand)
            await invalidateFrequencyCache()
            return
        }
        try Task.checkCancellation()
        try await setFrequency(receive, vfo: routing.receive)
        try Task.checkCancellation()
        try await setFrequency(transmit, vfo: routing.transmit)
    }

    /// The band a Main / Sub routing names, `nil` for A / B.
    private static func band(of vfo: VFO) -> Band? {
        switch vfo {
        case .main: return .main
        case .sub: return .sub
        case .a, .b: return nil
        }
    }

    /// Validates `routing` (or picks the default) against this radio.
    func resolvedSatelliteRouting(_ routing: SatelliteVFORouting?) throws -> SatelliteVFORouting {
        guard let routing else { return try defaultSatelliteRouting() }
        guard routing.receive != routing.transmit else {
            throw RigError.invalidParameter("Receive and transmit must use different VFOs")
        }
        let caps = capabilities
        for vfo in [routing.receive, routing.transmit] {
            switch vfo {
            case .main, .sub:
                guard caps.hasDualReceiver else {
                    throw RigError.unsupportedOperation("\(radio.fullName) has no Main/Sub receivers")
                }
            case .b:
                guard caps.hasVFOB else {
                    throw RigError.unsupportedOperation("\(radio.fullName) has no VFO B")
                }
            case .a:
                break
            }
        }
        return routing
    }
}
