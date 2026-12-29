import Foundation

// MARK: - `I`, `X`, `s` and `v` on the IC-9100 / IC-9700 / IC-910H
//
// `v` on the IC-9100 / IC-910H answers `RPRT -11`, as rigctl does: their
// `.get_vfo` is commented out (`ic9100.c:257`, `ic910.c:329`), so
// `rig_get_vfo` returns `-RIG_ENAVAIL` (`rig.c:4270-4276`). Until 2026-12-26
// we answered the last selection.
//
// In satellite mode (IC-9100 and IC-9700, which cache the state):
//
// - `I` and `X` with Hamlib's cached split off fail. `rig_set_split_freq` /
//   `rig_set_split_mode` first turn split on toward `otherVFO`
//   (`rig.c:5420-5433`, `5846-5859`): measured `16 5A`, `0F 01`, then
//   `ic9700_set_vfo` refuses `otherVFO` (`ic9700.c:558-576`) and rigctl
//   answers `RPRT -1` (`RPRT -9` when the radio NAKs the `0F 01`). We answer
//   `RPRT -1` with nothing sent: the `0F 01` would ask the radio for split
//   in satellite mode, which Hamlib itself says cannot work. Until
//   2026-12-26 they wrote the Sub band.
// - IC-9700, with Hamlib's cached split on (after `S 1 Sub` / `S 1 Main`,
//   until an `s` reads split off from the radio): `I` / `X` write the Sub
//   band and select Main again, with Hamlib's frames
//   (IcomCIVProtocol+SatelliteSplitWrite). The `I` prefix follows Hamlib's
//   current VFO as RigctldCommandHandler+HamlibCurrentVFO models it: while
//   that is `currVFO` (unknown) Hamlib selects its default first
//   (`07 D0`, `03`, `03` twice). Hamlib's current VFO is Main afterwards
//   (`S 0 VFOA`, `s`: `0 Main`, measured). Until 2026-12-28 these answered
//   `RPRT -1` (bench recheck 2026-12-27). The IC-9100 still refuses: its
//   Hamlib path differs and is not modelled.
// - `i` and `x` with the cached split on: RigctldCommandHandler+SatelliteSplitReads.
// - `s` reports TX `Sub` (`icom_get_split_vfos_from_snapshot`,
//   `icom.c:5934-5965`: RX Main, TX Sub in satellite mode); measured
//   `0 Sub`. We read `16 5A` once after `0F`, where Hamlib reads it twice.

extension RigctldCommandHandler {

    /// `I` / `X` on an IC-9100 / IC-9700 in satellite mode: the IC-9700's
    /// Sub-band write with the cached split on, otherwise Hamlib's failure as
    /// `RPRT -1`; `nil` outside satellite mode, to go on as usual.
    ///
    /// - Parameter command: `.setSplitFrequency` or `.setSplitMode`.
    /// - Returns: The response, or `nil`.
    /// - Throws: A command error from the radio, or an unknown mode name.
    func satelliteModeSplitWrite(for command: RigctldCommand) async throws -> RigctldResponse? {
        guard let icom = await rigController.rawProtocol as? IcomCIVProtocol,
              await icom.isSatelliteModeRouting else { return nil }
        guard icom.radioModel == .ic9700, cachedSplit == true else {
            return .error(.invalidParam, command: command)
        }
        let written: Bool
        switch command {
        case .setSplitFrequency(let hz):
            let unknown = await hamlibCurrentVFOName() == "currVFO"
            written = try await icom.writeSatelliteTransmitFrequency(hz, currentVFOUnknown: unknown)
            if written { await rigController.invalidateFrequencyCache() }
        case .setSplitMode(let name, let passband):
            let mode = try parseMode(name)
            written = try await icom.writeSatelliteTransmitMode(
                mode, passband: passband ?? IcomCIVProtocol.normalPassband)
            if written { await rigController.invalidateModeCache() }
        default:
            return nil
        }
        guard written else { return .error(.invalidParam, command: command) }
        hamlibCurrentVFO = .named(VFO.main.rigctldName)
        return .ok(command: command)
    }

    /// The `s` TX VFO in satellite mode on the IC-9100 / IC-9700 (`Sub`), or
    /// `nil` when satellite mode is off or the radio is another one. Reads
    /// `16 5A` first, as Hamlib does after `0F`.
    func satelliteModeSplitTXVFOName(_ icom: IcomCIVProtocol) async -> String? {
        guard IcomCIVProtocol.satelliteModeVFOModels.contains(icom.radioModel) else { return nil }
        _ = try? await icom.getFunction(.satelliteMode)
        return await icom.isSatelliteModeRouting ? VFO.sub.rigctldName : nil
    }

    /// Models whose Hamlib caps have no `get_vfo` and that this bridge
    /// answers `v` for with `RPRT -11`: `rig_get_vfo` returns `-RIG_ENAVAIL`
    /// (`rig.c:4270-4276`) because `.get_vfo` is commented out
    /// (`ic9100.c:257`, `ic910.c:329`). Measured: rigctl `v` on the IC-9100
    /// fails. The IC-9700 has no `get_vfo` either (`ic9700.c:493`) but is
    /// hardware-verified and keeps its answer, pending an owner decision.
    static let noGetVFOModels: Set<IcomRadioModel> = [.ic9100, .ic910h]
}
