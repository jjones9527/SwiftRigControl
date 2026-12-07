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
    /// Memory name (Hamlib `channel_desc`), empty when the radio has none.
    public var name: String = ""
    /// Transmit frequency in Hz when the channel is split, else 0.
    public var txFrequency: Double = 0
    /// Hamlib's name for the transmit mode when split, else empty.
    public var txMode: String = ""
    /// Whether the channel stores a split (Hamlib `RIG_SPLIT_ON`).
    public var split: Bool = false
    /// Repeater offset in Hz.
    public var offset: Int = 0
    /// Tuning step in Hz.
    public var tuningStep: Int = 0
    /// DCS code as Hamlib prints it (`dcs_code`), 0 when off.
    public var dcsCode: Int = 0
    /// DCS squelch code, 0 when off.
    public var dcsSquelch: Int = 0
    /// Hamlib function names stored with the channel (`TONE`, `TSQL`, `REV`, ...).
    public var functions: [String] = []
    /// Memory scan group (Hamlib `scan_group`).
    public var scanGroup: Int = 0
    /// Whether the channel is skipped by scanning (Hamlib `RIG_CHFLAG_SKIP`).
    public var skip: Bool = false
    /// Whether the channel is stored with the data-mode flag (Hamlib `RIG_CHFLAG_DATA`).
    public var dataFlag: Bool = false
    /// Passband width of the transmit side in Hz when split, else 0.
    public var txWidth: Int = 0
    /// Antenna number as the backend stores it (Hamlib `ant`).
    public var antenna: Int = 0
    /// Level values stored with the channel, by Hamlib level name (`ATT`, `PREAMP`, ...).
    public var levels: [String: Double] = [:]
    /// Memory bank (Hamlib `bank_num`).
    public var bank: Int = 0
    /// The VFO name the backend leaves in `chan->vfo`, overriding `isMemory`
    /// (for example `VFO` after `kenwood_get_channel`).
    public var vfoName: String?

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
