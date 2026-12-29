import Foundation

// MARK: - IC-9100 / IC-9700 satellite mode and VFO selects
//
// Outside satellite mode the IC-9100's VFO cases are VFO A / B on the
// selected band (`07 00` / `07 01`, IcomCIVProtocol+DualVFO), and the
// IC-9700's are VFO A / B of the Main band reached with `0x25` / `0x26`
// (IcomCIVProtocol+SelectedVFOFrequency). In satellite mode Hamlib's
// `ic9700_set_vfo` (which the IC-9100 borrows, `ic9100.c:256`) turns A into
// Main and B into Sub, and refuses `MainA` ... `SubB` (`ic9700.c:558-576` at
// `ba5c3640c`); on the IC-9100 `vfo_fixup` has already turned Main / Sub into
// A / B (`misc.c:2252-2292`). So A and Main send `07 D0`, B and Sub `07 D1`.
// Measured with rigctl (`-o`) against a CI-V fake answering `16 5A` with `01`
// (2026-12-25): `V VFOA` and `V Main` send `07 D0`; `V VFOB` and `V Sub`
// `07 D1`; `F VFOB 435000000` sends `07 D1`, `05 00 00 00 35 04`; `V SubA`,
// `V MainB` and `V SubB` answer `RPRT -1` with no bytes. The IC-9700 the same
// (2026-12-26, stateful CI-V fake): `V VFOA` `07 D0`, `V VFOB` `07 D1`,
// `V MainA` ... `SubB` `RPRT -1`.
//
// IC-9700 only: satellite mode also clears its targetable VFO flags
// (`icom_satmode_fix`, `icom.c:1041-1057`), because the radio cannot execute
// `0x25` / `0x26` there (`icom.c:1040`, `7564`). Frequency then goes through
// the band select and `03` / `05` (measured: `F 435200000` sends `05`, `f`
// on Sub `03`). Mode on B / Sub does too, with Hamlib's reads and writes
// (IcomCIVProtocol+SatelliteModeMode); mode on A / Main keeps its bytes.
//
// Hamlib knows the state from `icom_get_func` / `icom_set_func`, which cache
// it (`icom.c:7561-7580`, `7832-7856`), and reads it at open on radios whose
// `has_get_func` includes `RIG_FUNC_SATMODE` (`icom.c:1200-1205`). Here
// ``satelliteModeActive`` follows `setFunction` / `getFunction`
// (`.satelliteMode`) and a `16 5A` read at `connect` on the IC-9100 and
// IC-9700. A failed read leaves it off, as Hamlib's ignored result does.
//
// Not the IC-910H: `ic910_set_func` / `ic910_get_func` send `1A 07` with
// `icom_set_raw` / `icom_get_raw` (`ic910.c:146-163`), which never cache the
// state, so Hamlib keeps `07 00` / `07 01` there. Measured: after
// `U SATMODE 1`, `V VFOB` still sends `07 01`.
//
// The rigctld split commands in satellite mode (`S` turning it on and off,
// `s` answering Sub) are in RigctldCommandHandler+SatelliteSplit; `i` / `x`
// reading the Sub band in IcomCIVProtocol+SatelliteSplitRead; `I` / `X`
// writing it in IcomCIVProtocol+SatelliteSplitWrite.

extension IcomCIVProtocol {

    /// Models whose VFO selects follow the satellite-mode state.
    static let satelliteModeVFOModels: Set<IcomRadioModel> = [.ic9100, .ic9700]

    /// Whether the VFO cases select bands now: the IC-9100 or IC-9700 in
    /// satellite mode.
    var routesVFOsToBands: Bool {
        satelliteModeActive && Self.satelliteModeVFOModels.contains(radioModel)
    }

    /// Whether the satellite mode last read or set is on, on the models that
    /// follow it (the IC-9100 and IC-9700); `false` elsewhere.
    public var isSatelliteModeRouting: Bool { routesVFOsToBands }

    /// The `07` select for `vfo`: the command set's, or in satellite mode on
    /// the IC-9100 / IC-9700 `07 D0` for A / Main and `07 D1` for B / Sub.
    func vfoSelectCommand(_ vfo: VFO) -> (command: [UInt8], data: [UInt8])? {
        guard routesVFOsToBands else { return commandSet.selectVFOCommand(vfo) }
        let band = (vfo == .a || vfo == .main) ? CIVFrame.VFOSelect.main : CIVFrame.VFOSelect.sub
        return ([CIVFrame.Command.selectVFO], [band])
    }

    /// Writes `hz` to a band's dial: `07 D0` / `07 D1`, `05 f`, then
    /// `restore`'s band select when it is another band. The A / B the
    /// band has selected is not changed, and ``currentVFO`` is kept, as
    /// `selectBand(_:)` keeps it. Used by the satellite Doppler helper on the
    /// IC-9100 / IC-910H (`RigController+SatelliteDoppler.swift`), where the
    /// VFO cases are A / B outside satellite mode (always, on the IC-910H).
    ///
    /// - Parameters:
    ///   - hz: The frequency in hertz.
    ///   - band: The band to write.
    ///   - restore: The band to select afterwards, also when the write
    ///     fails; `nil` leaves `band` selected.
    /// - Throws: A command error; the write's error wins over the restore's.
    func setFrequency(_ hz: UInt64, onBand band: Band, thenSelect restore: Band?) async throws {
        try await withCATTransaction {
            try await selectBandInTransaction(band)
            let restore = restore == band ? nil : restore
            do {
                try await writeFrequencyOnSelectedVFO(hz)
            } catch {
                if let restore { try? await selectBandInTransaction(restore) }
                throw error
            }
            if let restore { try await selectBandInTransaction(restore) }
        }
    }

    /// Reads satellite mode at `connect` on the IC-9100 and IC-9700
    /// (`icom.c:1200-1205`).
    func readSatelliteModeAtConnect() async {
        guard Self.satelliteModeVFOModels.contains(radioModel) else { return }
        _ = try? await getFunctionInTransaction(.satelliteMode)
    }
}
