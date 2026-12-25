import Foundation

// MARK: - IC-9100 satellite mode and VFO selects
//
// Outside satellite mode the IC-9100's VFO cases are VFO A / B on the
// selected band (`07 00` / `07 01`, IcomCIVProtocol+DualVFO). In satellite
// mode Hamlib's `ic9700_set_vfo` (which the IC-9100 borrows, `ic9100.c:256`)
// turns A into Main and B into Sub, and refuses `MainA` ... `SubB`
// (`ic9700.c:558-576` at `ba5c3640c`); `vfo_fixup` has already turned Main /
// Sub into A / B (`misc.c:2252-2292`). So A and Main send `07 D0`, B and Sub
// `07 D1`. Measured with rigctl (`-o`) against a CI-V fake answering `16 5A`
// with `01` (2026-12-25): `V VFOA` and `V Main` send `07 D0`; `V VFOB` and
// `V Sub` `07 D1`; `F VFOB 435000000` sends `07 D1`, `05 00 00 00 35 04`;
// `V SubA`, `V MainB` and `V SubB` answer `RPRT -1` with no bytes.
//
// Hamlib knows the state from `icom_get_func` / `icom_set_func`, which cache
// it (`icom.c:7561-7580`, `7832-7856`), and reads it at open on radios whose
// `has_get_func` includes `RIG_FUNC_SATMODE` (`icom.c:1200-1205`). Here
// ``satelliteModeActive`` follows `setFunction` / `getFunction`
// (`.satelliteMode`) and a `16 5A` read at `connect` on the IC-9100. A failed
// read leaves it off, as Hamlib's ignored result does.
//
// Not the IC-910H: `ic910_set_func` / `ic910_get_func` send `1A 07` with
// `icom_set_raw` / `icom_get_raw` (`ic910.c:146-163`), which never cache the
// state, so Hamlib keeps `07 00` / `07 01` there. Measured: after
// `U SATMODE 1`, `V VFOB` still sends `07 01`.
//
// Not the IC-9700, which keeps its own selects (IcomCIVProtocol+DualVFO)
// and sends no `16 5A` at connect: it is hardware-verified and its satellite
// routing is a separate change. Hamlib reads `16 5A` at its open too.
//
// Not modelled (Hamlib `ba5c3640c`): `icom_set_split_vfo` turning satellite
// mode on for `S 1 Main` / `S 1 Sub` and off for `S 1 VFOA` / `S 1 VFOB`
// (`icom.c:6934-6969`); and `rig_set_split_freq` / `rig_set_split_mode` in
// satellite mode, which turn it off (`I`) or fail (`X`, `ic9700_set_vfo` refuses
// `otherVFO`). Here `I` and `X` write the TX VFO, which in satellite mode is
// the Sub band.

extension IcomCIVProtocol {

    /// Models whose VFO selects follow the satellite-mode state.
    static let satelliteModeVFOModels: Set<IcomRadioModel> = [.ic9100]

    /// Whether the VFO cases select bands now: the IC-9100 in satellite mode.
    var routesVFOsToBands: Bool {
        satelliteModeActive && Self.satelliteModeVFOModels.contains(radioModel)
    }

    /// The `07` select for `vfo`: the command set's, or in satellite mode on
    /// the IC-9100 `07 D0` for A / Main and `07 D1` for B / Sub.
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

    /// Reads satellite mode at `connect` on the IC-9100 (`icom.c:1200-1205`).
    func readSatelliteModeAtConnect() async {
        guard Self.satelliteModeVFOModels.contains(radioModel) else { return }
        _ = try? await getFunctionInTransaction(.satelliteMode)
    }
}
