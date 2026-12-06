import Foundation

/// A memory channel as a radio backend's own `get_channel` reports it
/// (Hamlib `channel_t`, as printed by rigctl's `dump_chan`).
///
/// Only the fields a backend fills in are non-zero; Hamlib leaves the rest
/// zeroed and `h` prints them as such. Frequencies are in Hz, tones in tenths
/// of a hertz.
public struct NativeChannel: Sendable, Equatable {
    /// Channel number that was read.
    public var number: Int
    /// `true` when the radio reports the channel as a memory (Hamlib `RIG_VFO_MEM`),
    /// `false` for `RIG_VFO_CURR`.
    public var isMemory: Bool
    /// Receive frequency in Hz; 0 for an empty channel.
    public var frequency: Double
    /// Hamlib's name for the mode (`rig_strrmode`), or empty.
    public var mode: String
    /// Passband width in Hz, 0 when the backend does not report one.
    public var width: Int
    /// Repeater shift as Hamlib prints it: `None`, `+` or `-`.
    public var shift: String
    /// RIT offset in Hz.
    public var rit: Int
    /// XIT offset in Hz.
    public var xit: Int
    /// CTCSS encode tone in tenths of a hertz, 0 when off.
    public var ctcssTone: Int
    /// CTCSS squelch tone in tenths of a hertz, 0 when off.
    public var ctcssSquelch: Int

    /// Creates a channel; every field but the number defaults to "empty".
    public init(
        number: Int, isMemory: Bool = true, frequency: Double = 0, mode: String = "", width: Int = 0,
        shift: String = "None", rit: Int = 0, xit: Int = 0, ctcssTone: Int = 0, ctcssSquelch: Int = 0
    ) {
        self.number = number
        self.isMemory = isMemory
        self.frequency = frequency
        self.mode = mode
        self.width = width
        self.shift = shift
        self.rit = rit
        self.xit = xit
        self.ctcssTone = ctcssTone
        self.ctcssSquelch = ctcssSquelch
    }
}
