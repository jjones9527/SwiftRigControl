import Foundation

// Select-operate-restore for operations that reach a VFO or band through a
// `0x07` select.
//
// Why: `0x03`, `0x04`, `0x05`, `0x06`, `0x1A 0x06`, `0x15 0x01` and the
// receiver settings act on whichever VFO / band the radio has selected, so
// reaching another one means selecting it first. Until v1.6.0 the protocol
// never selected the previous one again. On the bench (IC-9700, 2026-12-24,
// Main selected) `\get_vfo_info Sub` left the radio on Sub: `07 D2` then
// answered Sub, `l AF` and `l STRENGTH` read the Sub band, and a memory
// write (which goes through the selected VFO) stored the Sub band. The
// poller reads Main then Sub, so every tick left the radio on Sub.
//
// Hamlib selects the VFO it last knew was current again after the
// operation, also when the operation failed, and reports the operation's
// error first (Hamlib `ba5c3640c`: `rig.c:3366-3381` in `rig_get_freq`,
// the same "try and revert even if we had an error" at `rig.c:3700`
// (`rig_set_mode`) and `rig.c:3893` (`rig_get_mode`); in the Icom backend
// `set_vfo_curr(rig, vfo_save, ...)` at `icom.c:1573-1579` (set_freq),
// `1786-1792` (get_freq), `2469-2470` (set_mode), `2899-2900` (get_mode)).
// `set_vfo_curr` sends nothing when the target already is the current VFO
// (`icom.c:10178`, "only need to set vfo if it's changed").
//
// The rule here: the VFO to restore is ``currentVFO``, the VFO last chosen
// with an explicit `selectVFO` / `selectBand` / `selectBandVFO` or last read
// with `07 D2` (at connect on the models that have it, or by
// `selectedVFO()`; `IcomCIVProtocol+SelectedVFORead.swift`), else `.a`
// (Main / VFO A) after `connect`. No restore is sent when that VFO's select
// frame is byte-identical to the target's (`.a` and `.main` are both
// `07 D0` on Main/Sub radios).
//
// Divergences from Hamlib:
// - The select before the operation is still sent when the target is the
//   current VFO. `currentVFO` is a belief: the operator can change the
//   selection on the front panel, and the unconditional select is what
//   keeps `getFrequency(vfo: .main)` reading Main in that case. Hamlib
//   skips it (`icom.c:10178`). Only the restore is skipped. Exception:
//   rigctld requests with no VFO token (below).
// - Unknown state. Like Hamlib, the models that register `icom_get_vfo`
//   (IC-7600, IC-7610, IC-7760, IC-7800, IC-785x) read `07 D2` at connect
//   (`rig.c:2180-2184`) and restore to the reading. On every other Icom
//   (the IC-9700's `.get_vfo` is commented out, `ic9700.c:493`) Hamlib
//   selects Main / VFO A before the first VFO-targeted operation
//   (`icom_set_default_vfo`, `icom.c:1261-1333`) and restores to that.
//   This protocol starts from `.a` there (and on a failed `07 D2` read)
//   without sending that select, so it restores Main / VFO A: where Hamlib
//   leaves those radios. Not restoring while the state is unknown would
//   leave the IC-9700, which has no `get_vfo`, with the bench bug.
// - IC-9700 (`.mainSubDualVFO`): one `currentVFO` value cannot hold both a
//   band and that band's A/B. A band select (`D0` / `D1`) is restored to
//   the band ``currentVFO`` implies: Sub when it is `.sub`, otherwise Main
//   (the reading `selectedVFONumber` uses). An A/B select (`00` / `01`) is
//   restored only when ``currentVFO`` is `.a` or `.b`; when it is `.main`
//   or `.sub` the band's previous A/B is unknown and nothing is sent, as
//   Hamlib does not restore an unknown VFO (`rig.c:3369`,
//   `if (curr_vfo != RIG_VFO_NONE)`).

// Radios without select routing (`requiresVFOSelection` false, a `07`
// select exists): IC-7000, IC-703, IC-718, IC-7200, IC-735, IC-7410,
// IC-751, IC-R6, IC-R7100, IC-R75, IC-RX7, ID-31, ID-51, ID-52, ID-52 PLUS.
//
// Why: their frequency, mode and receiver-setting commands act on the
// selected VFO and nothing selected another one, so after `selectVFO(.b)`
// (rigctld `V VFOB`) an explicit `.a` wrote VFO B (and an explicit `.b`
// with A selected wrote A). Hamlib declares these models
// `targetable_vfo = 0` with `set_vfo = icom_set_vfo` (e.g. `ic7200.c:184`
// / `260`, `id51.c:126` / `191` at `ba5c3640c`). For a VFO that is neither
// `RIG_VFO_CURR` nor the current one, `rig_set_freq` selects it, writes and
// selects the saved VFO again, also after a failed write (`rig.c:2894`,
// `2992-3001`, `3094-3100`); `rig_get_freq` (`rig.c:3301`, `3346`),
// `rig_set_mode` (`rig.c:3610`, `3649`) and `rig_get_mode` (`rig.c:3856`,
// `3870`) do the same. When the target is the current VFO Hamlib calls the
// backend directly, with no select (`rig.c:2894-2895`).
//
// The rule here: when the target selects the same VFO as ``currentVFO``
// nothing changes (one bare frame, as through v1.6.0 and as Hamlib).
// Otherwise select the target, operate, select ``currentVFO`` again; the
// restore also runs when the operation fails, and the operation's error
// wins. Unlike the routed radios above, no select is sent for the current
// VFO: that keeps the ID-51 (bench-verified) bytes for the common case.
//
// Divergences: the IC-R6, IC-RX7 and ID-31 have no `set_vfo` in Hamlib, so
// Hamlib refuses another VFO (`rig.c:2992`, `-RIG_ENAVAIL`); here a target
// other than ``currentVFO`` can only arise after a `selectVFO` the radio
// accepted, and the restore puts it back there. Hamlib's `icom_set_freq`
// also reads `03` before writing (`icom.c:1515`); not sent here, as on
// every other Icom. Xiegu G90 / X6100 / X6200 are excluded (Hamlib
// addresses them with `0x25`; see `hamlibTargetableXieguModels`).
//
// Receiver settings and DCD route the same way (decided 2026-12-28, #16).
// Hamlib switches for every one of them on `targetable_vfo = 0`: for a VFO
// that is neither `RIG_VFO_CURR` nor the current one, `rig_get_dcd`
// (`rig.c:5034-5055`), `rig_set_ts` / `rig_get_ts` (`rig.c:7123-7139`,
// `7186-7200`), `rig_set_rptr_shift` / `rig_get_rptr_shift`
// (`rig.c:5141-5156`, `5210-5225`) and `rig_set_rptr_offs` /
// `rig_get_rptr_offs` (`rig.c:5273-5288`, `5341-5356`) call `prepare_vfo`,
// the backend and `finish_vfo` (`rig.c:504-526`: select, operate, select
// the saved VFO, the operation's error first). The `tones.c` CTCSS / DCS
// calls (`tones.c:121-137` and the seven like it) use
// `rig_prepare_setting` / `rig_restore_vfo` instead, which ignore a failed
// restore; here a failed restore after a successful operation is thrown
// for those too, as for every other routed call. Radios with no `07`
// select for the target, and the Xiegu models above, still refuse receiver
// B before any I/O while A is selected (`requireReachableVFO`).

// Current-VFO requests through the rigctld bridge:
//
// A rigctld request with no VFO token (or `currVFO`) means "the VFO the
// radio has selected". Hamlib passes `RIG_VFO_CURR` to the backend
// (`rig.c:3300-3314` at ba5c3640c: `rig_get_freq` calls `caps->get_freq`
// directly for `RIG_VFO_CURR` or the current VFO), and `set_vfo_curr`
// returns without I/O for `RIG_VFO_CURR` (`icom.c:10142-10148`) and for
// the VFO it believes is current (`icom.c:10177-10179`). So `f` is a plain
// `03` on the IC-7100 and IC-7600, with no `07` before or after. Through
// v1.6.0 the bridge sent `07 00` / `07 D0` first, and every `rigctl -m 2`
// open reads the frequency, so an operator on VFO B / Sub was moved back
// to A / Main by a client merely connecting.
//
// `CurrentVFORequest.isActive` (Core/CurrentVFORequest.swift) is set by
// `RigctldCommandHandler` for a request with no VFO token (and by the health
// heartbeat); while it is set, an operation whose target
// selects the same VFO as ``currentVFO`` sends no select and no restore.
// Library callers (`rig.frequency()` defaults to `.a`, an explicit VFO A)
// keep the always-select rule above: that default is an explicit VFO, and
// changing it would change the bytes every existing API user sends.
// Explicit rigctld tokens (`f VFOA` while A is current) also keep the
// select, where Hamlib skips it (`icom.c:10177`); see the divergence above.

extension IcomCIVProtocol {

    /// Runs `body` with `vfo` selected when this radio reaches `vfo` through
    /// a `0x07` select, then selects ``currentVFO`` again when that differs
    /// from `vfo`. The restore also runs when `body` throws; `body`'s error
    /// wins over a failed restore. A failed restore after a successful
    /// `body` is thrown, as Hamlib returns `retval2` (`icom.c:1576-1579`).
    ///
    /// - Parameters:
    ///   - vfo: The VFO or band `body` must act on.
    ///   - selecting: `false` runs `body` on whatever is selected, with no
    ///     select or restore (the memory-channel path).
    ///   - body: The operation, run inside the caller's CAT transaction.
    /// - Returns: `body`'s result.
    func withVFOSelected<T: Sendable>(
        _ vfo: VFO, selecting: Bool = true, _ body: () async throws -> T
    ) async throws -> T {
        guard selecting, vfoSelectCommand(vfo) != nil else {
            return try await body()
        }
        guard capabilities.requiresVFOSelection else {
            return try await withOtherVFOSelected(vfo, body)
        }
        if CurrentVFORequest.isActive, selectsSameVFO(vfo, currentVFO) {
            // Hamlib `RIG_VFO_CURR`: no select, no restore (`icom.c:10142`).
            return try await body()
        }
        try await selectVFOInTransaction(vfo)
        guard let restore = vfoToRestore(afterSelecting: vfo) else {
            return try await body()
        }
        let result: T
        do {
            result = try await body()
        } catch {
            try? await selectVFOInTransaction(restore)
            throw error
        }
        try await selectVFOInTransaction(restore)
        return result
    }

    /// Refuses receiver B before any I/O when no select reaches it: it is
    /// not the selected VFO (``currentVFO``) and either this radio has no
    /// `07` select for it or it is one of ``hamlibTargetableXieguModels``
    /// (which act on the selected VFO). Otherwise ``withVFOSelected(_:selecting:_:)``
    /// selects it, operates and restores. Receiver A / Main is not checked:
    /// it is the radio's default and always has a select where one exists.
    ///
    /// - Parameters:
    ///   - vfo: The VFO the operation targets.
    ///   - operation: Named in the error, e.g. "DCD".
    /// - Throws: `RigError.unsupportedOperation` when `vfo` is unreachable.
    func requireReachableVFO(_ vfo: VFO, for operation: String) throws {
        guard vfo == .b || vfo == .sub, !selectsSameVFO(vfo, currentVFO) else { return }
        let reachable = vfoSelectCommand(vfo) != nil
            && (capabilities.requiresVFOSelection
                || !Self.hamlibTargetableXieguModels.contains(radioModel))
        if !reachable {
            throw RigError.unsupportedOperation("\(operation) cannot target receiver B on this model")
        }
    }

    /// Icom-family models with `requiresVFOSelection` false that Hamlib
    /// flags `RIG_TARGETABLE_FREQ | RIG_TARGETABLE_MODE` and addresses with
    /// `0x25` / `0x26` instead of a select (X6100 `xiegu.c:588`, X6200
    /// `xiegu.c:756`, G90 `xiegu.c:956` at `ba5c3640c`). Not modelled here:
    /// they keep acting on the selected VFO.
    static let hamlibTargetableXieguModels: Set<IcomRadioModel> = [
        .xieguG90, .xieguX6100, .xieguX6200,
    ]

    /// Select-operate-restore on radios without select routing
    /// (`requiresVFOSelection` false). See "Radios without select routing"
    /// at the top of this file.
    private func withOtherVFOSelected<T: Sendable>(
        _ vfo: VFO, _ body: () async throws -> T
    ) async throws -> T {
        guard !Self.hamlibTargetableXieguModels.contains(radioModel),
              !selectsSameVFO(vfo, currentVFO) else {
            return try await body()
        }
        let restore = currentVFO
        try await selectVFOInTransaction(vfo)
        let result: T
        do {
            result = try await body()
        } catch {
            try? await selectVFOInTransaction(restore)
            throw error
        }
        try await selectVFOInTransaction(restore)
        return result
    }

    /// The VFO to select after an operation that selected `target`, or
    /// `nil` when the radio is already there or the previous selection is
    /// unknown. See the rule at the top of this file.
    func vfoToRestore(afterSelecting target: VFO) -> VFO? {
        guard let targetSelect = vfoSelectCommand(target),
              let currentSelect = vfoSelectCommand(currentVFO) else {
            return nil
        }
        var restore = currentVFO
        let targetIsBand = Self.isBandSelect(targetSelect)
        if targetIsBand != Self.isBandSelect(currentSelect) {
            // Only `.mainSubDualVFO` radios mix the two kinds of select.
            guard targetIsBand else { return nil }
            restore = .main
        }
        guard let restoreSelect = vfoSelectCommand(restore),
              restoreSelect.command != targetSelect.command
                || restoreSelect.data != targetSelect.data else {
            return nil
        }
        return restore
    }

    /// Whether `first` and `second` are reached with byte-identical select
    /// frames (`.a` and `.main` are both `07 D0` on Main/Sub radios).
    func selectsSameVFO(_ first: VFO, _ second: VFO) -> Bool {
        guard let lhs = vfoSelectCommand(first),
              let rhs = vfoSelectCommand(second) else { return false }
        return lhs.command == rhs.command && lhs.data == rhs.data
    }

    /// Whether a select frame picks a band (`07 D0` / `07 D1`) rather than
    /// a VFO (`07 00` / `07 01`).
    private static func isBandSelect(_ select: (command: [UInt8], data: [UInt8])) -> Bool {
        select.data == [CIVFrame.VFOSelect.main] || select.data == [CIVFrame.VFOSelect.sub]
    }
}
