import Foundation

/// Levels addressed in Hamlib's own names and units.
///
/// These are the `RIG_LEVEL_*` settings without a dedicated SwiftRigControl
/// API, plus VOX delay and IF shift, whose existing APIs use a per-radio
/// 0–100 scale. Values use Hamlib's units (rig.h): see ``unit``. Which levels
/// a radio accepts comes from Hamlib's per-model `has_get_level` /
/// `has_set_level` declarations (``RigController/readableHamlibLevels``).
///
/// ```swift
/// try await rig.setLevel(.breakInDelay, value: 12)      // tenths of dots
/// let pbt = try await rig.level(.pbtInner)              // 0.0 ... 1.0
/// ```
public enum HamlibLevel: String, Sendable, CaseIterable, Codable {
    /// `VOXDELAY`: VOX delay, tenths of a second.
    case voxDelay = "VOXDELAY"
    /// `BKINDL`: CW break-in delay, tenths of dots.
    case breakInDelay = "BKINDL"
    /// `ANTIVOX`: anti-VOX level, 0.0 ... 1.0.
    case antiVOX = "ANTIVOX"
    /// `PBT_IN`: twin passband tuning, inner, 0.0 ... 1.0.
    case pbtInner = "PBT_IN"
    /// `PBT_OUT`: twin passband tuning, outer, 0.0 ... 1.0.
    case pbtOuter = "PBT_OUT"
    /// `NOTCHF`: manual notch frequency, Hz.
    case notchFrequency = "NOTCHF"
    /// `NOTCHF_RAW`: manual notch position, 0.0 ... 1.0.
    case notchRaw = "NOTCHF_RAW"
    /// `AGC_TIME`: AGC time constant, seconds (radio dependent).
    case agcTime = "AGC_TIME"
    /// `APF`: audio peak filter level, 0.0 ... 1.0.
    case audioPeakFilter = "APF"
    /// `SLOPE_LOW`: slope tuning low cut, Hz.
    case slopeLow = "SLOPE_LOW"
    /// `SLOPE_HIGH`: slope tuning high cut, Hz.
    case slopeHigh = "SLOPE_HIGH"
    /// `USB_AF`: USB/ACC audio output level, 0.0 ... 1.0.
    case usbAF = "USB_AF"
    /// `METER`: displayed meter, Hamlib `meter_level_e` value.
    case meter = "METER"
    /// `IF`: IF shift in signed Hz, or the raw 0–255 knob position on Icom.
    case ifShift = "IF"
    /// `BAL`: dual-watch balance, 0.0 ... 1.0 (Hamlib RIG_LEVEL_BALANCE).
    case balance = "BAL"
    /// `BAND_SELECT`: band, Hamlib `BAND_ENUM` value.
    case bandSelect = "BAND_SELECT"

    /// Hamlib's value type for this level.
    public enum Unit: Sendable {
        /// A float in 0.0 ... 1.0.
        case normalized
        /// An integer in the level's own unit (Hz, tenths, enum value).
        case integer
        /// A float in the level's own unit (seconds).
        case real
    }

    /// The level's value type (`RIG_LEVEL_IS_FLOAT` in Hamlib).
    public var unit: Unit {
        switch self {
        case .antiVOX, .pbtInner, .pbtOuter, .notchRaw, .audioPeakFilter, .usbAF, .balance: return .normalized
        case .agcTime: return .real
        default: return .integer
        }
    }

    /// Bit position in Hamlib's `RIG_LEVEL_*` mask (rig.h).
    var hamlibBit: Int {
        switch self {
        case .voxDelay: return 2
        case .ifShift: return 6
        case .audioPeakFilter: return 7
        case .pbtInner: return 9
        case .pbtOuter: return 10
        case .notchFrequency: return 15
        case .breakInDelay: return 18
        case .balance: return 19
        case .meter: return 20
        case .antiVOX: return 22
        case .slopeLow: return 23
        case .slopeHigh: return 24
        case .notchRaw: return 36
        case .bandSelect: return 49
        case .usbAF: return 50
        case .agcTime: return 52
        }
    }
}
