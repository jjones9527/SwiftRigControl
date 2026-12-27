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
// `S`, `s`, `I` and `X` (which turn split on, here as in Hamlib). With it off, `i` / `x` answer as Hamlib without I/O (not on
// the K3 / K3S). Until one of those commands runs it is unknown, where Hamlib
// assumes off (its cache starts at `RIG_SPLIT_OFF`): `i` / `x` then read the
// radio as before, so a client that never sends `S` / `s` still sees a
// front-panel split.
//
// `X` with split off turning split on, and the cache window in which `s`
// repeats the last split published instead of reading the radio (`0 None` on
// cache-only backends before any `S`): RigctldCommandHandler+SplitRouting.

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

    /// Updates ``cachedSplit`` and ``splitRouting`` after `S` or `s` succeeded
    /// (`I` and `X` publish in RigctldCommandHandler+SplitCommands).
    func noteSplitState(after command: RigctldCommand, response: RigctldResponse) async {
        guard response.returnCode == .ok else { return }
        switch command {
        case .setSplitVFO(let enabled, let transmit):
            if let vfo = transmit.flatMap({ try? parseVFO($0) }) {
                // Split off on the satellite-mode Icoms publishes the current
                // VFO (RigctldCommandHandler+HamlibCurrentVFO).
                var name = await publishedSplitVFOName(vfo)
                if !enabled, let icom = await rigController.rawProtocol as? IcomCIVProtocol,
                   Self.icomSatelliteModeSplitModels.contains(icom.radioModel),
                   let current = await hamlibCurrentVFOName() {
                    name = current
                }
                publishSplitRouting(enabled: enabled, transmit: name, refresh: false)
            } else {
                cachedSplit = enabled
                splitRouting = nil
            }
        case .getSplitVFO:
            guard response.data.count == 2 else { return }
            publishSplitRouting(enabled: response.data[0] == "1", transmit: response.data[1])
        default: break
        }
    }
}
