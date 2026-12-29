import Foundation

// MARK: - Hamlib-declared levels on every catalog radio
//
// rigctld refuses a level its backend does not declare before anything is
// sent, and the two directions answer differently (measured with
// `rigctld -m 3088` on simxiegug90 at ba5c3640c):
//
//   `L MICGAIN 0.5`  RPRT -11  rigctl_parse.c:4398-4407: not in
//                              has_set_level and no ext level of that name
//                              -> -RIG_ENAVAIL (rig_set_level would also
//                              answer -RIG_ENAVAIL, settings.c:91-94)
//   `l MICGAIN`      RPRT -1   rigctl_parse.c:4505-4514: not in
//                              has_get_level and no ext level -> "level not
//                              found", -RIG_EINVAL
//
// The library serves more levels than some backends declare (the G90's
// mic gain `14 0B` is in the G90 manual's CI-V table; the shared Icom code
// reads monitor gain, VOX gain and NB on every CI-V radio; the IC-703's
// CWPITCH / KEYSPD), so the bridge used to accept them. Every catalog radio
// mapped to a Hamlib model now answers as rigctld does, from the masks
// generated out of `rigctl -m <model> -u` (HamlibLevelManifest.masks).
// Levels Hamlib declares that the bridge does not implement keep their
// previous reply. The library API (`setMicGain(_:)` etc.) is unchanged.
// Radios without a Hamlib model in the catalog (the dummy radio, custom
// definitions) are not gated.
//
// Divergence: a level Hamlib declares but the library does not serve for
// that radio can be excluded in the generator (EXCLUDED in
// Scripts/generate-hamlib-level-manifest.py, each with its reason; listed
// at the top of HamlibLevelManifest.swift). It is then neither advertised
// in dump_state nor accepted, where rigctld would advertise it. Owner
// decision 2026-12-28; first used for the QCX/QDX's TS-480-derived masks.
//
// Ext levels: rigctld falls back to rig_ext_lookup on the token. No catalog
// backend has an ext level named like a RIG_LEVEL_* token (their names are
// `ifctr`, `essb`, `CONTOUR`, `MAXPOWER_HF`, ...; checked over every
// catalog model's `rigctl -u` "Extra levels" at ba5c3640c), so that
// fallback never applies to a token gated here.

extension RigctldCommandHandler {

    /// Hamlib has_get_level / has_set_level masks, by `RadioDefinition.fullName`,
    /// as rigctld's dump_state prints them (`rigctl_parse.c:5509-5510`):
    /// `get` includes STRENGTH when rig_init emulates it from RAWSTR
    /// (`src/rig.c:1397-1403`).
    static var hamlibDeclaredLevelMasks: [String: (get: UInt64, set: UInt64)] {
        HamlibLevelManifest.masks
    }

    /// Hamlib `RIG_LEVEL_*` bit for a rigctld level token (`src/misc.c:1028-1083`,
    /// `include/hamlib/rig.h`), or `nil` for a token Hamlib does not define
    /// (the bridge's own `IFFILTER`, `IF_SHIFT`).
    static func hamlibLevelBit(forToken token: String) -> Int? {
        if let level = HamlibLevel(rawValue: token) { return level.hamlibBit }
        let others = [
            "RAWSTR": 26, "SQLSTAT": 27, "SWR": 28, "ALC": 29, "STRENGTH": 30,
            "RFPOWER_METER": 32, "COMP_METER": 33, "VD_METER": 34, "ID_METER": 35,
            "NB": 38, "RFPOWER_METER_WATTS": 39, "TEMP_METER": 48,
        ]
        return others[token]
    }

    /// Refuses a level this model's Hamlib backend does not declare for this
    /// direction, before any I/O: `RPRT -11` for a set
    /// (`RigError.unsupportedOperation`), `RPRT -1` for a get
    /// (`RigError.invalidParameter`), as rigctld answers.
    func requireHamlibDeclaredLevel(_ token: String, set: Bool) throws {
        guard let declared = Self.hamlibDeclaredLevelMasks[rigController.radio.fullName],
              let bit = Self.hamlibLevelBit(forToken: token) else { return }
        guard (set ? declared.set : declared.get) & (UInt64(1) << UInt64(bit)) != 0 else {
            let name = rigController.radio.fullName
            if set {
                throw RigError.unsupportedOperation("\(token) is not a settable level on \(name) in Hamlib")
            }
            throw RigError.invalidParameter("\(token) is not a readable level on \(name) in Hamlib")
        }
    }
}
