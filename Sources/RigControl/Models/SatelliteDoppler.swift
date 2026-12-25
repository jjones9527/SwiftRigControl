import Foundation

// Satellite Doppler arithmetic. Pure values, no I/O.
//
// Scope: the library turns a range rate into dial frequencies. It does not
// predict orbits (no SGP4, no TLE parsing): that is a large subsystem with
// its own data feeds, and the app (or a predictor it already uses) supplies
// the range rate.
//
// Sign convention: range rate `v` is d|r|/dt, the rate of change of the
// station-to-satellite distance, positive when the satellite recedes.
// - Downlink: the satellite transmits `f`; the station hears
//   `f · (1 − v/c)` (lower while receding, higher while approaching).
// - Uplink: the satellite must hear `f`; the station transmits
//   `f · (1 + v/c)` so that, after the same shift on the way up, it arrives
//   at `f`.
// Both are first order in v/c. The exact non-relativistic uplink factor is
// `1 / (1 − v/c)` and the relativistic (transverse) term is of order
// `(v/c)² / 2`; at 7.5 km/s on 1.3 GHz both are below 1 Hz, so they are
// left out.

/// A satellite channel's nominal (as the satellite sees them) uplink and
/// downlink frequencies, in hertz.
///
/// For an FM single-channel satellite this is simply the published pair; for
/// a linear transponder, ``LinearTransponder/frequencies(forDownlink:)``
/// builds it from the point in the passband you want to work.
///
/// ```swift
/// // SO-50: uplink 145.850 MHz, downlink 436.795 MHz.
/// let so50 = SatelliteFrequencyPair(uplink: 145_850_000, downlink: 436_795_000)
/// ```
public struct SatelliteFrequencyPair: Sendable, Hashable, Codable {

    /// Frequency the satellite receives, in hertz (the station transmits
    /// near it).
    public var uplink: UInt64

    /// Frequency the satellite transmits, in hertz (the station receives
    /// near it).
    public var downlink: UInt64

    /// Creates a frequency pair.
    ///
    /// - Parameters:
    ///   - uplink: Nominal uplink frequency in hertz.
    ///   - downlink: Nominal downlink frequency in hertz.
    public init(uplink: UInt64, downlink: UInt64) {
        self.uplink = uplink
        self.downlink = downlink
    }
}

/// Doppler-corrected receive and transmit dial frequencies for one range-rate
/// sample.
///
/// The range rate is the rate of change of the distance between the station
/// and the satellite, in metres per second, **positive when the satellite is
/// receding** (after the time of closest approach) and negative while it
/// approaches. With `c` the speed of light:
///
/// - receive dial = downlink · (1 − v/c)
/// - transmit dial = uplink · (1 + v/c)
///
/// Both are first-order; the exact uplink factor `1/(1 − v/c)` and the
/// relativistic term differ by well under 1 Hz at orbital speeds, so they are
/// not applied. Results are rounded to the nearest hertz.
///
/// SwiftRigControl does not predict orbits: it has no SGP4 propagator and
/// does not read TLEs. Your app supplies the range rate from its own
/// predictor, or a position/velocity sample through
/// ``rangeRate(relativePosition:relativeVelocity:)``.
///
/// ```swift
/// let pair = SatelliteFrequencyPair(uplink: 145_850_000, downlink: 436_795_000)
/// // Satellite approaching at 6.2 km/s.
/// let correction = try DopplerCorrection(nominal: pair, rangeRate: -6_200)
/// print(correction.receiveFrequency)   // 436_804_033 (heard high)
/// print(correction.transmitFrequency)  // 145_846_984 (sent low)
/// try await rig.applyDopplerCorrection(correction)
/// ```
public struct DopplerCorrection: Sendable, Hashable {

    /// Speed of light in vacuum, metres per second.
    public static let speedOfLight: Double = 299_792_458

    /// Largest range-rate magnitude accepted, metres per second.
    ///
    /// Earth-orbiting satellites and the Moon stay far below it (LEO peaks
    /// near 7.5 km/s); the bound only rejects nonsense such as a unit error.
    public static let maximumRangeRate: Double = 100_000

    /// The nominal frequencies the correction was computed from.
    public let nominal: SatelliteFrequencyPair

    /// The range rate used, metres per second (positive = receding).
    public let rangeRate: Double

    /// Dial frequency to receive the downlink on, in hertz.
    public let receiveFrequency: UInt64

    /// Dial frequency to transmit the uplink on, in hertz.
    public let transmitFrequency: UInt64

    /// Computes the corrected dial frequencies for one range-rate sample.
    ///
    /// - Parameters:
    ///   - nominal: The satellite's uplink and downlink frequencies.
    ///   - rangeRate: Range rate in metres per second, positive when the
    ///     satellite recedes.
    /// - Throws: ``RigError/invalidParameter(_:)`` when `rangeRate` is not
    ///   finite or exceeds ``maximumRangeRate`` in magnitude.
    public init(nominal: SatelliteFrequencyPair, rangeRate: Double) throws {
        self.nominal = nominal
        self.rangeRate = rangeRate
        self.receiveFrequency = try Self.receiveFrequency(forDownlink: nominal.downlink, rangeRate: rangeRate)
        self.transmitFrequency = try Self.transmitFrequency(forUplink: nominal.uplink, rangeRate: rangeRate)
    }

    /// Receive shift in hertz: ``receiveFrequency`` minus the nominal
    /// downlink (negative while the satellite recedes).
    public var receiveShift: Int64 { Int64(receiveFrequency) - Int64(nominal.downlink) }

    /// Transmit shift in hertz: ``transmitFrequency`` minus the nominal
    /// uplink (positive while the satellite recedes).
    public var transmitShift: Int64 { Int64(transmitFrequency) - Int64(nominal.uplink) }

    /// The frequency a receiver must tune to hear `downlink`:
    /// `downlink · (1 − v/c)`, rounded to the nearest hertz.
    ///
    /// ```swift
    /// // 145.900 MHz from a satellite receding at 7 km/s: about 3.4 kHz low.
    /// let rx = try DopplerCorrection.receiveFrequency(forDownlink: 145_900_000, rangeRate: 7_000)
    /// // rx == 145_896_593
    /// ```
    ///
    /// - Parameters:
    ///   - downlink: Frequency the satellite transmits, in hertz.
    ///   - rangeRate: Range rate in metres per second, positive = receding.
    /// - Returns: The receive dial frequency in hertz.
    /// - Throws: ``RigError/invalidParameter(_:)`` for an invalid range rate.
    public static func receiveFrequency(forDownlink downlink: UInt64, rangeRate: Double) throws -> UInt64 {
        try scaled(downlink, by: 1 - (try checked(rangeRate)) / speedOfLight)
    }

    /// The frequency a transmitter must use so the satellite hears `uplink`:
    /// `uplink · (1 + v/c)`, rounded to the nearest hertz.
    ///
    /// ```swift
    /// // 435.000 MHz uplink, satellite receding at 7 km/s: send about 10.2 kHz high.
    /// let tx = try DopplerCorrection.transmitFrequency(forUplink: 435_000_000, rangeRate: 7_000)
    /// // tx == 435_010_157
    /// ```
    ///
    /// - Parameters:
    ///   - uplink: Frequency the satellite receives, in hertz.
    ///   - rangeRate: Range rate in metres per second, positive = receding.
    /// - Returns: The transmit dial frequency in hertz.
    /// - Throws: ``RigError/invalidParameter(_:)`` for an invalid range rate.
    public static func transmitFrequency(forUplink uplink: UInt64, rangeRate: Double) throws -> UInt64 {
        try scaled(uplink, by: 1 + (try checked(rangeRate)) / speedOfLight)
    }

    /// Range rate from one relative position and velocity sample: the
    /// component of the velocity along the line of sight, `(r · v) / |r|`.
    ///
    /// Use any consistent frame (for example ECEF or topocentric), with both
    /// vectors taken as satellite minus station, position in metres and
    /// velocity in metres per second.
    ///
    /// ```swift
    /// let v = DopplerCorrection.rangeRate(
    ///     relativePosition: SIMD3(1_000_000, 0, 0),
    ///     relativeVelocity: SIMD3(-3_000, 6_000, 0))
    /// // v == -3_000 (approaching)
    /// ```
    ///
    /// - Parameters:
    ///   - relativePosition: Satellite position minus station position.
    ///   - relativeVelocity: Satellite velocity minus station velocity.
    /// - Returns: Range rate in metres per second, positive when receding, or
    ///   `0` when the position is the zero vector.
    public static func rangeRate(relativePosition: SIMD3<Double>, relativeVelocity: SIMD3<Double>) -> Double {
        let r = relativePosition
        let distance = (r * r).sum().squareRoot()
        guard distance > 0 else { return 0 }
        return (r * relativeVelocity).sum() / distance
    }

    private static func checked(_ rangeRate: Double) throws -> Double {
        guard rangeRate.isFinite, abs(rangeRate) <= maximumRangeRate else {
            throw RigError.invalidParameter(
                "Range rate \(rangeRate) m/s is not a finite value within ±\(Int(maximumRangeRate)) m/s")
        }
        return rangeRate
    }

    private static func scaled(_ hz: UInt64, by factor: Double) throws -> UInt64 {
        let value = (Double(hz) * factor).rounded()
        guard value >= 0, value < Double(UInt64.max) else {
            throw RigError.invalidParameter("Corrected frequency for \(hz) Hz is out of range")
        }
        return UInt64(value)
    }
}

/// Which VFO or band receives the downlink and which transmits the uplink.
///
/// ```swift
/// // Hamlib's IC-9700 satellite-mode routing (the default for dual-receiver radios).
/// let routing = SatelliteVFORouting.mainReceiveSubTransmit
/// ```
public struct SatelliteVFORouting: Sendable, Hashable {

    /// The VFO or band tuned to the downlink.
    public var receive: VFO

    /// The VFO or band tuned to the uplink.
    public var transmit: VFO

    /// Creates a routing.
    ///
    /// - Parameters:
    ///   - receive: VFO or band that receives the downlink.
    ///   - transmit: VFO or band that transmits the uplink.
    public init(receive: VFO, transmit: VFO) {
        self.receive = receive
        self.transmit = transmit
    }

    /// Receive on Main, transmit on Sub: the satellite-mode routing Hamlib
    /// uses for Main/Sub radios such as the IC-9700 (`icom_tx_vfo`,
    /// `icom.c:3070-3077`, Hamlib `ba5c3640c`). The default for radios with a
    /// dual receiver.
    public static let mainReceiveSubTransmit = SatelliteVFORouting(receive: .main, transmit: .sub)

    /// Receive on VFO A, transmit on VFO B: ordinary split. The default for
    /// single-receiver radios with VFO B and split.
    public static let splitAB = SatelliteVFORouting(receive: .a, transmit: .b)
}
