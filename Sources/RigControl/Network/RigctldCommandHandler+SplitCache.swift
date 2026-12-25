import Foundation

// MARK: - `i` / `x` and the cached split state
//
// Hamlib answers these from its cached split state, not from the radio
// (`rig_get_cache_routing_snapshot`, Hamlib `ba5c3640c`):
// `rig_get_split_freq` answers 0 and `rig_get_split_mode` an empty mode with
// width 0 when the cached split is off (`rig.c:5634-5643`, `6080-6090`). Only
// the K3 / K3S read split first (`rig_get_split_read_routing`,
// `rig.c:5572-5589`).
//
// Measured with rigctld (default cache settings) against the dummy,
// simic7100, simic7600, simts590, simftdx101 and simft991 (2026-12-25):
// after `S 0 VFOA`, `i` is `0` and `x` an empty line then `0` on every one,
// also 1.2 s later.
//
// Here the handler keeps the same daemon-wide cache (``cachedSplit``), set by
// `S`, `s` and `I` (which turns split on, here as in Hamlib). With it off, `i` / `x` answer as Hamlib without I/O (not on
// the K3 / K3S). Until one of those commands runs it is unknown, where Hamlib
// assumes off (its cache starts at `RIG_SPLIT_OFF`): `i` / `x` then read the
// radio as before, so a client that never sends `S` / `s` still sees a
// front-panel split.
//
// Not modelled:
// - `X` with split off turning split on (`rig.c:5826-5840`): measured on the
//   dummy, simic7100, simts590 and simft991, but the K3 / K3S and K4 take
//   their own paths (`rig.c:5800-5824`) and the IC-9100 fails it (`RPRT -1`,
//   `ic9700_set_vfo` refuses `otherVFO`), so it is not one behaviour. `X`
//   writes the TX VFO's mode and leaves split as it is, as before.
// - The cache window in which `s` repeats the last `S` (TX VFO included)
//   instead of reading the radio (`rig.c:6795-6815`), and `s` answering
//   `0` / `None` on cache-only backends before any `S` (the dummy): `s`
//   reads the radio here (RigctldCommandHandler+SplitVFOName).

extension RigctldCommandHandler {

    /// Hamlib's answer for `i` / `x` while the cached split is off, else `nil`.
    func splitOffResponse(for command: RigctldCommand) async -> RigctldResponse? {
        guard cachedSplit == false else { return nil }
        if let elecraft = await rigController.rawProtocol as? ElecraftProtocol,
           [.k3, .k3S].contains(elecraft.model) { return nil }
        switch command {
        case .getSplitFrequency: return .frequency(0, command: command)
        case .getSplitMode: return .mode("", passband: 0, command: command)
        default: return nil
        }
    }

    /// Updates ``cachedSplit`` after a command that succeeded.
    func noteSplitState(after command: RigctldCommand, response: RigctldResponse) {
        guard response.returnCode == .ok else { return }
        switch command {
        case .setSplitVFO(let enabled, _): cachedSplit = enabled
        case .getSplitVFO: if let first = response.data.first { cachedSplit = first == "1" }
        case .setSplitFrequency: cachedSplit = true
        default: break
        }
    }
}
