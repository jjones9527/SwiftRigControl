import Foundation

// MARK: - Hamlib-declared levels on the Xiegu CI-V radios
//
// rigctld refuses a level its backend does not declare before anything is
// sent: rig_set_level / rig_get_level return -RIG_ENAVAIL (`RPRT -11`) when
// the bit is missing from has_set_level / has_get_level
// (`src/settings.c:91-94`, `175-178` at ba5c3640c).
//
// The library serves more levels on the Xiegu radios than Hamlib declares
// (the G90's mic gain `14 0B` is in the G90 manual's CI-V table, and the
// shared Icom code reads monitor gain, VOX gain and NB on every CI-V radio),
// so the bridge used to accept `L MICGAIN` on a G90. These models now answer
// as rigctld does, and leave the undeclared bits out of `dump_state`. The
// library API (`setMicGain(_:)` etc.) is unchanged.
//
// Only the Xiegu models are listed: elsewhere the bridge deliberately serves
// a few levels Hamlib's caps omit (the IC-703's CWPITCH / KEYSPD), and
// tightening those is a separate decision. The Eagle's `l RF` is not one of
// them: Hamlib declares it readable (`orion.h:456` at ba5c3640c).

extension RigctldCommandHandler {

    /// Hamlib has_get_level / has_set_level masks, by `RadioDefinition.fullName`.
    ///
    /// - G90: `G90_LEVELS` (`rigs/icom/xiegu.c:141`, used at `939-940`).
    /// - X6100, X6200: `X108G_LEVELS` (`xiegu.c:54`, used at `572-573` and
    ///   `740-741`).
    ///
    /// Set is `RIG_LEVEL_SET(levels)`, the levels less the read-only meters
    /// (`include/hamlib/rig.h:1201-1208`). Get adds `STRENGTH`, which
    /// rig_init emulates from `RAWSTR` when the caps have a `str_cal`, as all
    /// three do (`src/rig.c:1397-1403`; `xiegu.c:658, 834, 1023`).
    static let hamlibDeclaredLevelMasks: [String: (get: UInt64, set: UInt64)] = {
        func mask(_ bits: [Int]) -> UInt64 { bits.reduce(0) { $0 | (UInt64(1) << UInt64($1)) } }
        // PREAMP ATT AF RF SQL CWPITCH RFPOWER KEYSPD AGC
        let g90Set = [0, 1, 3, 4, 5, 11, 12, 14, 17]
        // + VOXDELAY NR PBT_IN PBT_OUT MICGAIN COMP BKINDL VOXGAIN NOTCHF_RAW
        let x108gSet = g90Set + [2, 8, 9, 10, 13, 16, 18, 21, 36]
        let meters = [26, 28, 30]                        // RAWSTR SWR STRENGTH
        let x108g = (get: mask(x108gSet + meters + [29]), set: mask(x108gSet)) // + ALC
        return [
            "Xiegu G90": (get: mask(g90Set + meters), set: mask(g90Set)),
            "Xiegu X6100": x108g,
            "Xiegu X6200": x108g,
        ]
    }()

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

    /// Throws `unsupportedOperation` (`RPRT -11`) when this model's Hamlib
    /// backend does not declare the level for this direction.
    func requireHamlibDeclaredLevel(_ token: String, set: Bool) throws {
        guard let declared = Self.hamlibDeclaredLevelMasks[rigController.radio.fullName],
              let bit = Self.hamlibLevelBit(forToken: token) else { return }
        guard (set ? declared.set : declared.get) & (UInt64(1) << UInt64(bit)) != 0 else {
            throw RigError.unsupportedOperation("\(token) is not a \(set ? "settable" : "readable") level on \(rigController.radio.fullName) in Hamlib")
        }
    }
}
