import Foundation

/// Radio parameters addressed in Hamlib's own names and units
/// (`RIG_PARM_*`): settings of the radio itself rather than of its receiver
/// or transmitter, such as display backlight, key beep and the clock.
///
/// Which parameters a radio accepts comes from its Hamlib `has_get_parm` /
/// `has_set_parm` declarations and the protocol's wire support
/// (``RigController/readableParameters``).
///
/// ```swift
/// try await rig.setParameter(.backlight, value: 0.5)
/// let seconds = try await rig.parameter(.time)   // seconds since midnight
/// ```
public enum HamlibParameter: String, Sendable, CaseIterable, Codable {
    /// `APO`: auto power-off delay in minutes (0 = off); radios round to
    /// their own steps.
    case autoPowerOff = "APO"
    /// `BACKLIGHT`: display brightness, 0.0 ... 1.0.
    case backlight = "BACKLIGHT"
    /// `BEEP`: key beep, 0 or 1.
    case beep = "BEEP"
    /// `KEYLIGHT`: button backlight, 0 or 1 on the radio (Hamlib types it
    /// as a float, so rigctld prints it as one).
    case keyLight = "KEYLIGHT"
    /// `SCREENSAVER`: radio-specific screen-saver timeout code.
    case screensaver = "SCREENSAVER"
    /// `TIME`: radio clock, seconds since midnight (whole minutes, except on
    /// the IC-R75, which keeps seconds).
    case time = "TIME"
    /// `AFIF`: USB audio source, 0 = AF, 1 = IF.
    case afif = "AFIF"
    /// `AFIF_LAN`: LAN audio source, 0 = AF, 1 = IF.
    case afifLAN = "AFIF_LAN"
    /// `AFIF_WLAN`: wireless-LAN audio source, 0 = AF, 1 = IF.
    case afifWLAN = "AFIF_WLAN"
    /// `AFIF_ACC`: ACC audio source, 0 = AF, 1 = IF.
    case afifACC = "AFIF_ACC"
    /// `KEYERTYPE`: keyer type, 0 = straight, 1 = bug, 2 = paddle.
    case keyerType = "KEYERTYPE"

    /// Bit in Hamlib's `has_get_parm` / `has_set_parm` masks (rig.h).
    public var hamlibMaskBit: UInt64 {
        switch self {
        case .autoPowerOff: return 1 << 1
        case .backlight: return 1 << 2
        case .beep: return 1 << 4
        case .time: return 1 << 5
        case .keyLight: return 1 << 7
        case .screensaver: return 1 << 8
        case .afif: return 1 << 9
        case .keyerType: return 1 << 11
        case .afifLAN: return 1 << 12
        case .afifWLAN: return 1 << 13
        case .afifACC: return 1 << 14
        }
    }

    /// Hamlib prints these with `%f` (`RIG_PARM_FLOAT_LIST`).
    var isFloatInHamlib: Bool { self == .backlight || self == .keyLight }

    /// Inclusive range accepted by ``RigController/setParameter(_:value:)``.
    var validRange: ClosedRange<Double> {
        switch self {
        case .backlight: return 0...1
        case .beep, .keyLight, .afif, .afifLAN, .afifWLAN, .afifACC: return 0...1
        case .keyerType: return 0...2
        case .screensaver: return 0...99
        case .autoPowerOff: return 0...1439
        case .time: return 0...86_399
        }
    }

    /// Whether only whole numbers are valid.
    var isInteger: Bool { self != .backlight }
}
