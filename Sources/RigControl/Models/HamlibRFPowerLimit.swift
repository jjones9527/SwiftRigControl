import Foundation

/// What Hamlib's set path does with `RIG_LEVEL_RFPOWER` before anything is
/// written, per model, for the Kenwood-, Elecraft K2- and Yaesu newcat-family
/// radios rigctld bridges. Surveyed at Hamlib upstream master `814b01163`.
///
/// `kenwood_set_level` (`kenwood.c:4020`) and `newcat_set_level`
/// (`newcat.c:4168`) start with `check_level_param` (`misc.c:1131`), which
/// returns `-RIG_EINVAL` when `val.f < level_gran[LVL_RFPOWER].min.f` or
/// `val.f > max.f`. Both sides are `float`, with no epsilon. Several Kenwood
/// set_level functions pass RFPOWER on to `kenwood_set_level`; others write
/// `PC` themselves and never check. Models without RFPOWER in
/// `has_set_level` get `-RIG_ENAVAIL` from `rig_set_level`
/// (`settings.c:90-92`).
///
/// Applied by rigctld `L RFPOWER` and ``RigController/setLevel(_:value:)``
/// only. ``RigController/setPower(_:)`` takes watts or percent and does not
/// apply these limits.
enum HamlibRFPowerLimit: Sendable, Equatable {
    /// `check_level_param` refuses `value < min || value > max`, compared as
    /// `Float`.
    case range(min: Float, max: Float)
    /// Hamlib has no RFPOWER set for the model.
    case unavailable

    /// `level_gran_kenwood.h:53` and `level_gran_elecraft.h:28`.
    static let kenwood = HamlibRFPowerLimit.range(min: 0.05, max: 1)
    /// The newcat default, `level_gran_yaesu.h:47`: `5.0/255.0` stored as a `float`.
    static let yaesuDefault = HamlibRFPowerLimit.range(min: Float(5.0 / 255.0), max: 1)
    /// The newcat models that override it with `.min = .05`.
    static let yaesu005 = HamlibRFPowerLimit.range(min: 0.05, max: 1)

    /// Keyed by `RadioDefinition.fullName`. A model that isn't listed has no
    /// Hamlib RFPOWER check: Icom and Xiegu (`icom_level_code` is the only
    /// limit), the K3/KX/K4, the Orion, the FTX-1 (`ftx1_set_power`), and the
    /// Kenwood set paths that write `PC` without checking: TS-570D/S
    /// (`ts570.c:379-383`), TS-870S (`ts870s.c:275-278`), PiHPSDR
    /// (`pihpsdr.c:819-822`).
    static let byModel: [String: HamlibRFPowerLimit] = [
        // kenwood_set_level, directly or as the RFPOWER default.
        "Kenwood TS-2000": kenwood,          // ts2000.c:516-517
        "FlexRadio SDR-Console": kenwood,    // ts2000.c:1953, ts2000_set_level
        "Kenwood TS-480SAT": kenwood,        // ts480.c:427
        "Kenwood TS-480HX": kenwood,         // RIG_MODEL_TS480 too
        "QRP Labs QCX/QDX": kenwood,         // ts480.c:1484, kenwood_ts480_set_level
        "Kenwood TS-590S": kenwood,          // ts590.c:682
        "Kenwood TS-590SG": kenwood,         // ts590.c:682
        "Kenwood TS-890S": kenwood,          // ts890s.c:54, then kenwood_set_level
        "Kenwood TS-990S": kenwood,          // ts990s.c:137, kenwood_set_level
        "Lab599 TX-500": kenwood,            // tx500.c:127, kenwood_set_level
        "FlexRadio PowerSDR": kenwood,       // flex6xxx.c:726-727
        "FlexRadio Thetis": kenwood,         // flex6xxx.c:1636, powersdr_set_level
        "Elecraft K2": kenwood,              // k2.c:240, level_gran_elecraft.h:28
        // flex6k_set_level refuses only above 1.0 (flex6xxx.c:757).
        "FlexRadio 6000-series": .range(min: -.infinity, max: 1),
        // No RFPOWER in has_set_level (or no set_level at all).
        "Kenwood TS-450S": .unavailable,     // ts450s.c:35
        "Kenwood TS-690S": .unavailable,     // ts690.c:35
        "Kenwood TS-850S": .unavailable,     // ts850.c:38
        "Kenwood TS-940S": .unavailable,     // ts940.c:33
        "Kenwood TS-950S": .unavailable,     // ts950.c:68, RIG_LEVEL_NONE
        "Kenwood TS-950SDX": .unavailable,   // ts950.c:215, RIG_LEVEL_NONE
        // newcat_set_level.
        "Yaesu FT-450": yaesuDefault,        // ft450.c:39
        "Yaesu FT-450D": yaesu005,           // yaesu.c:72
        "Yaesu FT-2000": yaesuDefault,       // ft2000.c:153
        "Yaesu FTDX-5000": yaesuDefault,     // ft5000.c:150
        "Yaesu FTDX-9000": yaesuDefault,     // ft9000.c:45
        "Yaesu FT-710": yaesu005,            // ft710.c:161
        "Yaesu FT-891": yaesu005,            // ft891.c:180
        "Yaesu FT-950": yaesu005,            // ft950.c:141
        "Yaesu FT-991": yaesu005,            // ft991.c:244
        "Yaesu FT-991A": yaesu005,           // RIG_MODEL_FT991 too
        "Yaesu FTDX-10": yaesu005,           // ftdx10.c:177
        "Yaesu FTDX-101D": yaesu005,         // ftdx101.c:233
        "Yaesu FTDX-1200": yaesu005,         // ft1200.c:207
        "Yaesu FTDX-3000": yaesu005,         // ft3000.c:288
        "Yaesu FTDX-101MP": .range(min: 0.025, max: 1), // ftdx101mp.c:121
    ]

    /// Throws what Hamlib returns for `L RFPOWER value` on `model`.
    ///
    /// - Parameters:
    ///   - value: The fraction as given, before any clamping.
    ///   - model: The radio's `RadioDefinition.fullName`.
    /// - Throws: `RigError.invalidParameter` (`-RIG_EINVAL`) outside the
    ///   model's range, `RigError.unsupportedOperation` (`-RIG_ENAVAIL`) on a
    ///   model without RFPOWER.
    static func check(_ value: Double, model: String) throws {
        switch byModel[model] {
        case nil:
            return
        case .unavailable:
            throw RigError.unsupportedOperation("RFPOWER is not settable on \(model) in Hamlib")
        case .range(let min, let max):
            let requested = Float(value)
            if requested < min || requested > max {
                throw RigError.invalidParameter("RFPOWER must be \(min) ... \(max) on \(model), got \(value)")
            }
        }
    }
}
