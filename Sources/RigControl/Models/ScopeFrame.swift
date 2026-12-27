import Foundation

/// One complete sweep of a radio's spectrum scope.
///
/// Delivered by ``RigController/startSpectrumScope()``. The library
/// reassembles the radio's scope data (on Icom, the `27 00` frames, which
/// arrive in several divisions over USB and in one over LAN) and yields a
/// frame when the last division of a sweep arrives. As in Hamlib, a division
/// lost in the middle of a sweep leaves zeros in ``amplitudes``;
/// ``filledRanges`` names those points so a waterfall can draw them as
/// missing rather than as no signal. A sweep whose last division is lost is
/// not delivered. Rendering is up to the app.
///
/// The fields mirror Hamlib's `struct rig_spectrum_line` (`include/hamlib/rig.h`).
///
/// ## Example
///
/// ```swift
/// let sweeps = try await rig.startSpectrumScope()
/// for await sweep in sweeps where !sweep.isOutOfRange {
///     let hzPerPoint = Double(sweep.spanHz) / Double(max(sweep.amplitudes.count, 1))
///     var levels = sweep.amplitudes.map { Double($0) / Double(sweep.maxAmplitude) }
///     for gap in sweep.filledRanges {
///         levels.replaceSubrange(gap, with: repeatElement(.nan, count: gap.count))
///     }
///     waterfall.append(row: levels, startHz: sweep.lowEdgeHz, step: hzPerPoint)
/// }
/// ```
public struct ScopeFrame: Sendable, Equatable {

    /// Which receiver's scope produced the sweep.
    ///
    /// Single-scope radios (IC-7300, IC-705, IC-905, IC-R8600) only send
    /// ``main``. Dual-scope radios (IC-7610, IC-7760, IC-7850/7851,
    /// IC-9700) send ``sub`` for the sub receiver's scope.
    public enum Receiver: Sendable, Equatable {
        /// The main receiver (Icom scope byte `00`).
        case main
        /// The sub receiver (Icom scope byte `01`).
        case sub
    }

    /// How the radio sweeps.
    public enum Mode: Sendable, Equatable {
        /// Centred on the operating frequency (Icom "Center").
        case center
        /// Between two fixed edges (Icom "Fixed").
        case fixed
        /// Centre mode that scrolls when the frequency leaves the span
        /// (Icom "Scroll-C").
        case scrollCenter
        /// Fixed mode that scrolls when the frequency leaves the span
        /// (Icom "Scroll-F").
        case scrollFixed
    }

    /// The scope that produced the sweep.
    public let receiver: Receiver

    /// The sweep mode the radio reported.
    public let mode: Mode

    /// Lower edge of the sweep in hertz. Negative only for a scrolling
    /// scope that has scrolled below 0 Hz, which the Icom protocol can
    /// report.
    public let lowEdgeHz: Int64

    /// Upper edge of the sweep in hertz.
    public let highEdgeHz: Int64

    /// Centre of the sweep in hertz (Hamlib: `high - span / 2`).
    public let centerHz: Int64

    /// Width of the sweep in hertz.
    public let spanHz: Int64

    /// Whether the radio flagged the sweep as out of range (the operating
    /// frequency is outside a fixed scope's edges). Out-of-range sweeps
    /// usually carry no amplitudes.
    public let isOutOfRange: Bool

    /// Amplitude of each point, low edge first, from `0` to
    /// ``maxAmplitude``. Icom sends 475 points (IC-7300, IC-705, IC-905,
    /// IC-9700, IC-R8600) or 689 (IC-7610, IC-7760, IC-7850/7851).
    public let amplitudes: [UInt8]

    /// The highest amplitude the model sends: 160 or 200 on Icom
    /// (Hamlib `data_level_max`).
    public let maxAmplitude: UInt8

    /// Index ranges of ``amplitudes`` that were not received and hold zeros:
    /// the points of divisions lost in the middle of a USB sweep, in order and
    /// not overlapping. Empty for a sweep that arrived whole (and always over
    /// LAN, where a sweep is one frame). Hamlib fills the same points with
    /// zeros and does not mark them.
    public let filledRanges: [Range<Int>]

    /// Whether any of ``amplitudes`` were filled with zeros for a lost
    /// division (``filledRanges`` is not empty).
    public var isGapFilled: Bool { !filledRanges.isEmpty }

    /// Creates a sweep. The library builds these from radio data; the
    /// initializer is public for previews and tests.
    ///
    /// - Parameters:
    ///   - receiver: The scope that produced the sweep.
    ///   - mode: The sweep mode.
    ///   - lowEdgeHz: Lower edge in hertz.
    ///   - highEdgeHz: Upper edge in hertz.
    ///   - centerHz: Centre in hertz.
    ///   - spanHz: Width in hertz.
    ///   - isOutOfRange: The radio's out-of-range flag.
    ///   - amplitudes: Amplitude of each point, low edge first.
    ///   - maxAmplitude: The highest amplitude the model sends.
    ///   - filledRanges: Points of `amplitudes` filled with zeros for lost
    ///     data; empty (the default) for a whole sweep.
    public init(
        receiver: Receiver,
        mode: Mode,
        lowEdgeHz: Int64,
        highEdgeHz: Int64,
        centerHz: Int64,
        spanHz: Int64,
        isOutOfRange: Bool,
        amplitudes: [UInt8],
        maxAmplitude: UInt8,
        filledRanges: [Range<Int>] = []
    ) {
        self.receiver = receiver
        self.mode = mode
        self.lowEdgeHz = lowEdgeHz
        self.highEdgeHz = highEdgeHz
        self.centerHz = centerHz
        self.spanHz = spanHz
        self.isOutOfRange = isOutOfRange
        self.amplitudes = amplitudes
        self.maxAmplitude = maxAmplitude
        self.filledRanges = filledRanges
    }
}
