import Foundation

/// A linear (SSB/CW) satellite transponder: an uplink passband relayed to a
/// downlink passband, inverted or not.
///
/// The mapping is by offset from the passband edge, in the satellite's frame
/// (nominal frequencies, before Doppler):
///
/// - Non-inverting: `uplink = uplinkLow + (downlink − downlinkLow)`.
/// - Inverting: `uplink = uplinkHigh − (downlink − downlinkLow)`, so the
///   sum `uplink + downlink` is constant. An inverting transponder also swaps
///   sidebands: transmit LSB to be heard in USB.
///
/// Tune the passband in nominal terms, then correct the pair for Doppler:
///
/// ```swift
/// // An inverting U/V transponder: 435.030-435.060 MHz up, 145.950-145.980 MHz down.
/// let transponder = try LinearTransponder(
///     uplink: 435_030_000...435_060_000,
///     downlink: 145_950_000...145_980_000,
///     isInverting: true)
/// if let pair = transponder.frequencies(forDownlink: 145_960_000) {
///     // pair.uplink == 435_050_000
///     let correction = try DopplerCorrection(nominal: pair, rangeRate: rangeRate)
///     try await rig.applyDopplerCorrection(correction)
/// }
/// ```
///
/// For an FM single-channel satellite use a ``SatelliteFrequencyPair``
/// directly.
public struct LinearTransponder: Sendable, Hashable {

    /// The uplink passband in hertz (satellite frame).
    public let uplink: ClosedRange<UInt64>

    /// The downlink passband in hertz (satellite frame).
    public let downlink: ClosedRange<UInt64>

    /// Whether the transponder inverts the passband (and the sideband).
    public let isInverting: Bool

    /// Creates a transponder.
    ///
    /// Published passbands sometimes differ in width by a few hundred hertz;
    /// the mapping is by offset from the low edge of the downlink, and a
    /// frequency whose counterpart falls outside the other passband maps to
    /// `nil`.
    ///
    /// - Parameters:
    ///   - uplink: Uplink passband in hertz.
    ///   - downlink: Downlink passband in hertz.
    ///   - isInverting: `true` for an inverting transponder.
    /// - Throws: ``RigError/invalidParameter(_:)`` if either passband is a
    ///   single frequency.
    public init(uplink: ClosedRange<UInt64>, downlink: ClosedRange<UInt64>, isInverting: Bool) throws {
        guard uplink.lowerBound < uplink.upperBound, downlink.lowerBound < downlink.upperBound else {
            throw RigError.invalidParameter("A transponder passband must span more than one frequency")
        }
        self.uplink = uplink
        self.downlink = downlink
        self.isInverting = isInverting
    }

    /// The uplink frequency that is relayed to `downlinkHz`.
    ///
    /// - Parameter downlinkHz: A nominal frequency inside ``downlink``.
    /// - Returns: The nominal uplink frequency, or `nil` when `downlinkHz` is
    ///   outside the downlink passband or its counterpart is outside the
    ///   uplink passband.
    public func uplinkFrequency(forDownlink downlinkHz: UInt64) -> UInt64? {
        guard downlink.contains(downlinkHz) else { return nil }
        let offset = downlinkHz - downlink.lowerBound
        if isInverting {
            guard offset <= uplink.upperBound - uplink.lowerBound else { return nil }
            return uplink.upperBound - offset
        }
        let hz = uplink.lowerBound + offset
        return uplink.contains(hz) ? hz : nil
    }

    /// The downlink frequency on which `uplinkHz` is relayed.
    ///
    /// - Parameter uplinkHz: A nominal frequency inside ``uplink``.
    /// - Returns: The nominal downlink frequency, or `nil` when `uplinkHz` is
    ///   outside the uplink passband or its counterpart is outside the
    ///   downlink passband.
    public func downlinkFrequency(forUplink uplinkHz: UInt64) -> UInt64? {
        guard uplink.contains(uplinkHz) else { return nil }
        let offset = isInverting ? uplink.upperBound - uplinkHz : uplinkHz - uplink.lowerBound
        let hz = downlink.lowerBound + offset
        return downlink.contains(hz) ? hz : nil
    }

    /// The nominal pair for listening on `downlinkHz`.
    ///
    /// - Parameter downlinkHz: A nominal frequency inside ``downlink``.
    /// - Returns: The pair, or `nil` as for ``uplinkFrequency(forDownlink:)``.
    public func frequencies(forDownlink downlinkHz: UInt64) -> SatelliteFrequencyPair? {
        uplinkFrequency(forDownlink: downlinkHz).map {
            SatelliteFrequencyPair(uplink: $0, downlink: downlinkHz)
        }
    }

    /// The mode to transmit so the downlink is heard in `downlinkMode`:
    /// LSB and USB (and CW and CW-R) swap on an inverting transponder; every
    /// other mode, and every mode on a non-inverting one, is unchanged.
    ///
    /// - Parameter downlinkMode: The mode you receive in.
    /// - Returns: The mode to transmit in.
    public func uplinkMode(forDownlinkMode downlinkMode: Mode) -> Mode {
        guard isInverting else { return downlinkMode }
        switch downlinkMode {
        case .usb: return .lsb
        case .lsb: return .usb
        case .cw: return .cwR
        case .cwR: return .cw
        case .dataUSB: return .dataLSB
        case .dataLSB: return .dataUSB
        default: return downlinkMode
        }
    }
}

/// How far a correction must move before it is worth retuning the radio.
///
/// ```swift
/// let policy = DopplerUpdatePolicy(receiveThreshold: 50, transmitThreshold: 50)
/// ```
public struct DopplerUpdatePolicy: Sendable, Hashable {

    /// Minimum change of the receive frequency, in hertz, that triggers a
    /// retune. `0` retunes on every sample.
    public var receiveThreshold: UInt64

    /// Minimum change of the transmit frequency, in hertz, that triggers a
    /// retune. `0` retunes on every sample.
    public var transmitThreshold: UInt64

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - receiveThreshold: Receive-side step in hertz.
    ///   - transmitThreshold: Transmit-side step in hertz.
    public init(receiveThreshold: UInt64, transmitThreshold: UInt64) {
        self.receiveThreshold = receiveThreshold
        self.transmitThreshold = transmitThreshold
    }

    /// 20 Hz each way: SSB and CW through a linear transponder, where a
    /// 20 Hz error is barely audible (operators use 10 to 100 Hz).
    public static let linear = DopplerUpdatePolicy(receiveThreshold: 20, transmitThreshold: 20)

    /// 1 kHz each way: FM, whose receive filter tolerates a few kilohertz
    /// (operators use 1 to 5 kHz steps).
    public static let fm = DopplerUpdatePolicy(receiveThreshold: 1_000, transmitThreshold: 1_000)
}

/// Decides, sample by sample, when a Doppler correction should be sent to the
/// radio.
///
/// Feed it range-rate samples from your predictor; it returns a correction
/// when either dial frequency has moved by at least the policy's threshold
/// since the last one it returned, when ``nominal`` has changed (the operator
/// moved in the passband), or on the first sample.
///
/// ```swift
/// var tracker = DopplerTracker(
///     nominal: SatelliteFrequencyPair(uplink: 145_850_000, downlink: 436_795_000),
///     policy: .fm)
/// try await rig.prepareSatelliteOperation()
/// for await rangeRate in predictor.rangeRates {        // your app's stream
///     guard let correction = try tracker.update(rangeRate: rangeRate) else { continue }
///     do {
///         try await rig.applyDopplerCorrection(correction)
///     } catch {
///         tracker.reset()   // retune on the next sample
///         throw error
///     }
/// }
/// ```
public struct DopplerTracker: Sendable {

    /// The nominal frequencies to track. Changing it forces the next
    /// ``update(rangeRate:)`` to return a correction.
    public var nominal: SatelliteFrequencyPair

    /// The retune thresholds.
    public var policy: DopplerUpdatePolicy

    /// The last correction ``update(rangeRate:)`` returned, or `nil` before the
    /// first one and after ``reset()``.
    public private(set) var lastCorrection: DopplerCorrection?

    /// Creates a tracker.
    ///
    /// - Parameters:
    ///   - nominal: The nominal frequencies to track.
    ///   - policy: Retune thresholds (default ``DopplerUpdatePolicy/linear``).
    public init(nominal: SatelliteFrequencyPair, policy: DopplerUpdatePolicy = .linear) {
        self.nominal = nominal
        self.policy = policy
    }

    /// Computes the correction for `rangeRate` and returns it if the radio
    /// should be retuned; otherwise returns `nil`.
    ///
    /// A returned correction becomes ``lastCorrection``. If sending it to the
    /// radio fails, call ``reset()`` so the next sample retunes.
    ///
    /// - Parameter rangeRate: Range rate in metres per second, positive when
    ///   the satellite recedes.
    /// - Returns: The correction to apply, or `nil` when neither frequency has
    ///   moved by its threshold.
    /// - Throws: ``RigError/invalidParameter(_:)`` for an invalid range rate.
    public mutating func update(rangeRate: Double) throws -> DopplerCorrection? {
        let correction = try DopplerCorrection(nominal: nominal, rangeRate: rangeRate)
        if let last = lastCorrection, last.nominal == nominal,
           Self.distance(last.receiveFrequency, correction.receiveFrequency) < policy.receiveThreshold,
           Self.distance(last.transmitFrequency, correction.transmitFrequency) < policy.transmitThreshold {
            return nil
        }
        lastCorrection = correction
        return correction
    }

    /// Forgets the last correction, so the next ``update(rangeRate:)``
    /// returns one.
    public mutating func reset() {
        lastCorrection = nil
    }

    private static func distance(_ a: UInt64, _ b: UInt64) -> UInt64 {
        a > b ? a - b : b - a
    }
}
