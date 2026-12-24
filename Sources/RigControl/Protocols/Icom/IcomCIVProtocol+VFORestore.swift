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
// with `07 D2` (`selectedVFO()`, `ReadsSelectedVFO.swift`), or `.a`
// (Main / VFO A) after `connect`. No restore is sent when that VFO's select
// frame is byte-identical to the target's (`.a` and `.main` are both
// `07 D0` on Main/Sub radios).
//
// Divergences from Hamlib:
// - The select before the operation is still sent when the target is the
//   current VFO. `currentVFO` is a belief: the operator can change the
//   selection on the front panel, and the unconditional select is what
//   keeps `getFrequency(vfo: .main)` reading Main in that case. Hamlib
//   skips it (`icom.c:10178`). Only the restore is skipped.
// - Unknown state. Hamlib reads `07 D2` at open on the models that
//   register `icom_get_vfo` (IC-7600, IC-7610, IC-7760, IC-7800, IC-785x;
//   `rig.c:2182-2184`, `icom.c:3018-3070`); on every other Icom (the
//   IC-9700's `.get_vfo` is commented out, `ic9700.c:493`) it selects
//   Main / VFO A before the first VFO-targeted operation
//   (`icom_set_default_vfo`, `icom.c:1261-1333`) and restores to that.
//   This protocol starts from `.a` on every model and does not read
//   `07 D2` at connect, so it restores Main / VFO A: where Hamlib leaves
//   the radios without `get_vfo`. On the `get_vfo` models, until something
//   reads `07 D2` (rigctld `v`, `RigController.currentVFO()`), an operator
//   who had Sub selected at connect is returned to Main after the first
//   Sub operation, where Hamlib would return them to Sub. Not restoring
//   while the state is unknown would leave the IC-9700, which has no
//   `get_vfo`, with the bench bug.
// - IC-9700 (`.mainSubDualVFO`): one `currentVFO` value cannot hold both a
//   band and that band's A/B. A band select (`D0` / `D1`) is restored to
//   the band ``currentVFO`` implies: Sub when it is `.sub`, otherwise Main
//   (the reading `selectedVFONumber` uses). An A/B select (`00` / `01`) is
//   restored only when ``currentVFO`` is `.a` or `.b`; when it is `.main`
//   or `.sub` the band's previous A/B is unknown and nothing is sent, as
//   Hamlib does not restore an unknown VFO (`rig.c:3369`,
//   `if (curr_vfo != RIG_VFO_NONE)`).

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
// ``requestTargetsCurrentVFO`` is set by `RigctldCommandHandler` for a
// request with no VFO token; while it is set, an operation whose target
// selects the same VFO as ``currentVFO`` sends no select and no restore.
// Library callers (`rig.frequency()` defaults to `.a`, an explicit VFO A)
// keep the always-select rule above: that default is an explicit VFO, and
// changing it would change the bytes every existing API user sends.
// Explicit rigctld tokens (`f VFOA` while A is current) also keep the
// select, where Hamlib skips it (`icom.c:10177`); see the divergence above.

extension IcomCIVProtocol {

    /// Whether the operation in progress was requested for the radio's
    /// current VFO (a rigctld request with no VFO token). Set by the
    /// rigctld bridge only; see the note at the top of this file.
    @TaskLocal static var requestTargetsCurrentVFO = false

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
        guard selecting, capabilities.requiresVFOSelection,
              commandSet.selectVFOCommand(vfo) != nil else {
            return try await body()
        }
        if Self.requestTargetsCurrentVFO, selectsSameVFO(vfo, currentVFO) {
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

    /// The VFO to select after an operation that selected `target`, or
    /// `nil` when the radio is already there or the previous selection is
    /// unknown. See the rule at the top of this file.
    func vfoToRestore(afterSelecting target: VFO) -> VFO? {
        guard let targetSelect = commandSet.selectVFOCommand(target),
              let currentSelect = commandSet.selectVFOCommand(currentVFO) else {
            return nil
        }
        var restore = currentVFO
        let targetIsBand = Self.isBandSelect(targetSelect)
        if targetIsBand != Self.isBandSelect(currentSelect) {
            // Only `.mainSubDualVFO` radios mix the two kinds of select.
            guard targetIsBand else { return nil }
            restore = .main
        }
        guard let restoreSelect = commandSet.selectVFOCommand(restore),
              restoreSelect.command != targetSelect.command
                || restoreSelect.data != targetSelect.data else {
            return nil
        }
        return restore
    }

    /// Whether `first` and `second` are reached with byte-identical select
    /// frames (`.a` and `.main` are both `07 D0` on Main/Sub radios).
    func selectsSameVFO(_ first: VFO, _ second: VFO) -> Bool {
        guard let lhs = commandSet.selectVFOCommand(first),
              let rhs = commandSet.selectVFOCommand(second) else { return false }
        return lhs.command == rhs.command && lhs.data == rhs.data
    }

    /// Whether a select frame picks a band (`07 D0` / `07 D1`) rather than
    /// a VFO (`07 00` / `07 01`).
    private static func isBandSelect(_ select: (command: [UInt8], data: [UInt8])) -> Bool {
        select.data == [CIVFrame.VFOSelect.main] || select.data == [CIVFrame.VFOSelect.sub]
    }
}
