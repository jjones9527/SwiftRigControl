import Foundation

/// AGC (Automatic Gain Control) support for Icom radios.
///
/// Icom's `0x16 0x12` AGC byte is **model-specific** — it is *not*
/// Hamlib's `RIG_AGC_*` enum (`OFF=0, FAST=2, SLOW=3, MEDIUM=5`) and
/// not the generic `D_AGC_*` defaults in `icom_defs.h`. Mappings come
/// from model-specific Hamlib tables or verified manufacturer commands
/// (including legacy models). Hamlib translates its model-specific tables on both
/// set (`icom.c` `RIG_LEVEL_AGC` in `icom_set_level`) and get
/// (`icom_get_level`, rejecting unknown bytes with `-RIG_EPROTO`).
///
/// Pre-v1.2.17 this file sent the `RIG_AGC_*` enum values on the
/// wire: `.fast` → `0x02` (MID on the radio), `.medium` → `0x05`
/// (rejected), and a radio reporting FAST (`0x01`) could not be
/// read back. It also routed IC-7300 / IC-7610 / IC-7851 / IC-705
/// etc. to model-guarded helpers that threw `unsupportedOperation`.
extension IcomCIVProtocol {
    // MARK: - Unified AGC Control

    /// Sets the AGC speed for Icom radios.
    ///
    /// The speed is translated to the radio's own CI-V byte using the
    /// verified per-model table from Hamlib or the manufacturer.
    ///
    /// ```swift
    /// try await proto.setAGC(.fast)
    /// ```
    ///
    /// - Parameter speed: The desired AGC speed.
    /// - Throws: `RigError.unsupportedOperation` if this model has no
    ///   known AGC table; `RigError.invalidParameter` if the speed is
    ///   not available on this model; `RigError.commandFailed` if the
    ///   radio rejects the command.
    public func setAGC(_ speed: AGCSpeed) async throws {
        try await withCATTransaction {
            try await setAGCInTransaction(speed)
        }
    }

    func setAGCInTransaction(_ speed: AGCSpeed) async throws {
        guard let table = Self.agcTable(for: radioModel) else {
            throw RigError.unsupportedOperation("AGC control not implemented for \(radioModel.rawValue)")
        }
        guard let code = table.first(where: { $0.speed == speed })?.code else {
            throw RigError.invalidParameter("\(speed.rawValue) AGC not supported on \(radioModel.rawValue)")
        }
        // setFunctionIC7600 / getFunctionIC7600 are the generic
        // 0x16 <sub> helpers despite their names — no model guard.
        try await setFunctionIC7600(CIVFrame.FunctionCode.agc, value: code)
    }

    /// Gets the current AGC speed from Icom radios.
    ///
    /// - Returns: Current AGC speed.
    /// - Throws: `RigError.unsupportedOperation` if this model has no
    ///   known AGC table; `RigError.invalidResponse` if the radio
    ///   reports a byte outside the table (Hamlib: `-RIG_EPROTO`).
    public func getAGC() async throws -> AGCSpeed {
        try await withCATTransaction {
            try await getAGCInTransaction()
        }
    }

    func getAGCInTransaction() async throws -> AGCSpeed {
        guard let table = Self.agcTable(for: radioModel) else {
            throw RigError.unsupportedOperation("AGC control not implemented for \(radioModel.rawValue)")
        }
        let code = try await getFunctionIC7600(CIVFrame.FunctionCode.agc)
        guard let speed = table.first(where: { $0.code == code })?.speed else {
            throw RigError.invalidResponse
        }
        return speed
    }

    // MARK: - AGC Mapping

    /// Per-model AGC translation table from Hamlib's `icom_priv_caps`
    /// or an explicitly cited manufacturer command table.
    ///
    /// - Parameter model: The Icom (or CI-V clone) model.
    /// - Returns: `(speed, CI-V byte)` pairs, or `nil` when the model
    ///   has no table we have cross-checked.
    static func agcTable(for model: IcomRadioModel) -> [(speed: AGCSpeed, code: UInt8)]? {
        switch model {
        case .ic7600, .ic7610, .ic7100, .ic7000, .ic7760, .ic905, .ic9100:
            // ic7600.c:161-167, ic7610.c:167-173, ic7100.c:199-205,
            // ic7000.c:192+ — FAST/MID/SLOW only, no OFF. The IC-7760
            // rejects OFF (Hamlib 04f897d dropped it from ic7760.c).
            // IC-905: ic905.c:174-179 and CI-V guide (revision 2), p.5.
            // IC-9100: Instruction Manual revision 2a, p.185, 16/12.
            // Its missing Hamlib private table falls back to incorrect generic
            // enum bytes; the manufacturer's FAST=01/MID=02/SLOW=03 wins.
            return [(.fast, 0x01), (.medium, 0x02), (.slow, 0x03)]

        case .ic7300, .ic7300mk2, .ic9700, .ic705,
             .ic7700, .ic7800, .ic7851, .ic7850, .icr9500:
            // ic7300.c:454-460 (IC-7300), :563-569 (MK2), :670-676
            // (IC-9700), :726-732 (IC-705); ic7700.c:125+,
            // ic7800.c:137+, ic785x.c:156-162 (the
            // IC-7850 and IC-7851 share it; the IC-7850 was missing).
            // IC-R9500: Instruction Manual revision 03, p.13-4, 16/12:
            // OFF=0/FAST=1/MID=2/SLOW=3, unlike generic Hamlib fallback.
            // Hamlib notes that on the IC-7300 family OFF is really
            // driven by the AGC time constant, but still maps it to
            // 0x00 here — we match that for parity.
            return [(.off, 0x00), (.fast, 0x01), (.medium, 0x02), (.slow, 0x03)]

        case .ic7200:
            // ic7200.c:106+ — no MID; SLOW is 0x02.
            return [(.off, 0x00), (.fast, 0x01), (.slow, 0x02)]

        case .ic703, .ic706mkiig:
            // IC-703 Instruction Manual, p.72, 16/12: FAST=1/SLOW=2.
            // IC-706MKIIG Japanese Instruction Manual revision 7a, p.72, 16/12,
            // also explicitly specifies 1=FAST/2=SLOW.
            // No OFF or MID value is documented for this command.
            return [(.fast, 0x01), (.slow, 0x02)]

        case .icr75:
            // IC-R75 Instruction Manual revision 5, p.41: OFF=0,
            // S-FAST=1/FAST=2/SLOW=3; superfast is distinct from FAST.
            return [(.off, 0x00), (.superfast, 0x01), (.fast, 0x02), (.slow, 0x03)]

        case .ic7410:
            // ic7410.c:102+ — order is reversed: SLOW=1, MID=2, FAST=3.
            return [(.off, 0x00), (.slow, 0x01), (.medium, 0x02), (.fast, 0x03)]

        case .ic746, .ic746pro, .ic7400:
            // ic746.c ic746_priv_caps / ic746pro_priv_caps (the IC-7400
            // is the European IC-746PRO): SLOW=1, MID=2, FAST=3.
            return [(.off, 0x00), (.slow, 0x01), (.medium, 0x02), (.fast, 0x03)]

        case .ic756, .ic756pro, .ic756proII, .ic756proIII, .icr8600:
            // ic756.c ic756/pro/pro2/pro3_priv_caps, icr8600.c
            // icr8600_priv_caps: FAST/MID/SLOW, no OFF.
            return [(.fast, 0x01), (.medium, 0x02), (.slow, 0x03)]

        case .xieguG90, .xieguX6200:
            // xiegu.c g90_priv_caps (upstream 5ac54e5b): OFF/FAST/SLOW/AUTO,
            // no MID.
            // X6200: Radioddity's firmware V1.0.6 CI-V guide, pp.7–8,
            // explicitly documents the same mapping for reads and writes.
            return [(.off, 0x00), (.fast, 0x01), (.slow, 0x02), (.auto, 0x03)]

        case .xieguX6100:
            // Radioddity Extended Manual v1.1.8, p.119: OFF=0/FAST=1.
            // Codes 2/3 are called MID/SLOW there, but p.33 lists only
            // OFF/FAST/SLOW/AUTO. Keep the ambiguous values unavailable
            // until a firmware-specific trace or corrected table resolves it.
            //
            // Re-checked 2026-12-24 (wave 2), still unsettled:
            // - The p.119 table is Xiegu's shared CI-V table; its `16 12`
            //   row carries no per-rig note, so it also claims MID/SLOW for
            //   the G90, whose own CAT manual says SLOW=2/AUTO=3 (Hamlib
            //   `g90_priv_caps`, `xiegu.c:892-905` at ba5c3640c). The X6200
            //   guide says the same. That points at OFF/FAST/SLOW/AUTO but
            //   is sibling evidence, not an X6100 reading.
            // - Hamlib has no X6100 table: `x6100_priv_caps`
            //   (`xiegu.c:533-546`) sets no `agc_levels`, so it sends the
            //   generic bytes (FAST=2, SLOW=3, MID=5, AUTO=6,
            //   `icom_defs.h:235-241`), which match neither reading: p.119
            //   has FAST=1 and no code above 3.
            // A `16 12` read with the radio on AGC-S and AGC-A settles it.
            return [(.off, 0x00), (.fast, 0x01)]

        default:
            // The remaining models have no `agc_levels` in Hamlib, which
            // then sends the generic D_AGC_* bytes (icom_defs.h:235-241:
            // FAST 0x02, MID 0x05). Those don't match the CI-V manuals we
            // have, so we don't copy them without model-specific evidence.
            return nil
        }
    }
}
