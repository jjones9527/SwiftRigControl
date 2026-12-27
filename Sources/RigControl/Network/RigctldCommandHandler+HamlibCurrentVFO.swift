import Foundation

// MARK: - Hamlib's current VFO before it is known (`currVFO` / `otherVFO`)
//
// Hamlib `ba5c3640c` names split VFOs from its cached current VFO. `rig_open`
// reads it with `get_vfo` when the backend has one; otherwise the cache holds
// `RIG_VFO_CURR` (`rig.c:2182-2195`) until something selects a VFO. On the
// Icoms that also read the frequency with `25 00` at open
// (`x25x26_always`, `icom.c:1734-1747`, so no `07` select there) and have
// no `get_vfo`, that lasts into a real session, not just a cold rigctl
// process: IC-705, IC-905, IC-7300, IC-7300MK2 and IC-9700
// (``currentVFOUnknownAtOpenModels``). The IC-910H too (no `25`; its open
// read leaves it, measured). The IC-9100 selects VFO A at open and names it
// `MainA` (non-targetable, `set_vfo_curr` in `icom_get_freq`, `icom.c:1765`).
// Radios with `get_vfo` (IC-7600, IC-7610, IC-7760, IC-7800, IC-785x), `25`
// refused (IC-7100) or never used (IC-7700, `ic7700.c:158`) know it after
// open and keep our names.
//
// While unknown (measured with one rigctl process, ACK CI-V fake and
// simic7300, 2026-12-27):
//
// - `s` from the radio prints `0 currVFO` with split off and `1 otherVFO` with
//   it on (`icom_get_split_vfos_from_snapshot`, `icom.c:5888-5913`:
//   `current_vfo`, and `vfo_fixup(RIG_VFO_OTHER)` with no current VFO,
//   `misc.c:2224-2244`). This is why the IC-7300 / IC-7300MK2 `s` audit rows
//   differed.
// - `I` and `X` turning split on publish `otherVFO` (IC-705, IC-905, IC-7300,
//   IC-9700: `I 14100000`, `s` is `1 otherVFO`).
// - `S` selects the receive VFO on these (`icom_set_split_vfo`,
//   `icom.c:6972-6981`), after which it is known (`S 1 VFOB`, `s`: `1 VFOB`),
//   as after `V`. `F`, `M`, `f` and `I` leave it unknown.
//
// The satellite-mode Icoms (IC-9700, IC-9100, IC-910H) pass `S` the
// current VFO as the receive VFO (`rig.c:6539-6582`), so `S` never selects
// one there, and with split off Hamlib publishes the current VFO as the TX
// VFO (`rig.c:6639-6646`): `S 0 VFOA`, `s` is `0 currVFO` (IC-9700,
// IC-910H), `0 MainA` (IC-9100); after `V VFOB`, `0 VFOB`; after `V SubA`,
// `0 SubA`. `V Main` / `V Sub` keep their names on the IC-9700
// (`vfo_fixup` leaves its VFOs alone, `misc.c:2172-2186`) and become `VFOA`
// / `VFOB` on the IC-9100 / IC-910H. The IC-9700's `I` / `X` publish
// `otherVFO` whatever the current VFO (same `vfo_fixup` exception). Its
// `i` / `x` in satellite mode select Sub and then Main, after which the
// current VFO is `Main` (`S 0 VFOA`, `s`: `0 Main`;
// RigctldCommandHandler+SatelliteSplitReads).
//
// Not modelled: other Hamlib paths that select a VFO (`G`, memory channel
// reads), and the `07 00` select before `S` on these radios while the current
// VFO is unknown (we send `0F` only).

/// What the bridge knows of Hamlib's cached current VFO.
enum HamlibCurrentVFO: Sendable, Equatable {
    /// As `rig_open` left it: per radio (``RigctldCommandHandler/hamlibCurrentVFOName()``).
    case atOpen
    /// A name to print, which our own VFO tracking does not give.
    case named(String)
    /// The same as the controller's last selected VFO.
    case followsSelection
}

extension RigctldCommandHandler {

    /// Icoms whose Hamlib cache holds `currVFO` after open: `x25x26_always`
    /// with no `get_vfo` (`ic705.c:294`, `ic905.c:199`, `ic7300.c:289`,
    /// `399`, `ic9700.c:205`), and the IC-910H.
    static let currentVFOUnknownAtOpenModels: Set<IcomRadioModel> = [
        .ic705, .ic905, .ic7300, .ic7300mk2, .ic9700, .ic910h,
    ]

    /// Hamlib's current VFO name where it differs from our tracking
    /// (`currVFO`, `MainA`, ...), or `nil` when ours applies.
    func hamlibCurrentVFOName() async -> String? {
        switch hamlibCurrentVFO {
        case .followsSelection: return nil
        case .named(let name): return name
        case .atOpen:
            guard let icom = await rigController.rawProtocol as? IcomCIVProtocol else { return nil }
            if Self.currentVFOUnknownAtOpenModels.contains(icom.radioModel) { return "currVFO" }
            return icom.radioModel == .ic9100 ? "MainA" : nil
        }
    }

    /// `vfo_fixup(RIG_VFO_OTHER)` while Hamlib's current VFO is
    /// ``hamlibCurrentVFOName()`` (`misc.c:2224-2244`): the other of A / B or
    /// Main / Sub, else `otherVFO`. Always `otherVFO` on the IC-9700. `nil`
    /// when our tracking applies.
    func hamlibOtherVFOName() async -> String? {
        if let icom = await rigController.rawProtocol as? IcomCIVProtocol, icom.radioModel == .ic9700 {
            return "otherVFO"
        }
        guard let current = await hamlibCurrentVFOName() else { return nil }
        let other = ["VFOA": "VFOB", "VFOB": "VFOA", "Main": "Sub", "Sub": "Main", "SubA": "SubB", "SubB": "SubA"]
        return other[current] ?? "otherVFO"
    }

    /// `I` turning split on with the current VFO unknown leaves it known:
    /// VFO A, Main on the IC-9700 (`X` does not). Measured: IC-7300
    /// `I 14100000`, then `s` with split read off is `0 VFOA`; IC-9700 `0 Main`.
    func noteHamlibCurrentVFOAfterSplitFrequency() async {
        guard await hamlibCurrentVFOName() == "currVFO",
              let icom = await rigController.rawProtocol as? IcomCIVProtocol else { return }
        if icom.radioModel == .ic9700 {
            hamlibCurrentVFO = .named(VFO.main.rigctldName)
        } else if !Self.icomSatelliteModeSplitModels.contains(icom.radioModel) {
            hamlibCurrentVFO = .followsSelection
        }
    }

    /// Updates ``hamlibCurrentVFO`` after a successful `V` or `S`.
    func noteHamlibCurrentVFO(after command: RigctldCommand, response: RigctldResponse) async {
        guard response.returnCode == .ok else { return }
        let satellite = (await rigController.rawProtocol as? IcomCIVProtocol)
            .map { Self.icomSatelliteModeSplitModels.contains($0.radioModel) } ?? false
        switch command {
        case .setVFO(let token):
            guard satellite, let icom = await rigController.rawProtocol as? IcomCIVProtocol else {
                hamlibCurrentVFO = .followsSelection
                return
            }
            if Self.bandVFOTokens[token] != nil || icom.radioModel == .ic9700 {
                let vfo = try? parseVFO(token)
                hamlibCurrentVFO = .named(vfo?.rigctldName ?? token)
            } else if let vfo = try? parseVFO(token) {
                hamlibCurrentVFO = .named(vfo == .a || vfo == .main ? VFO.a.rigctldName : VFO.b.rigctldName)
            }
        case .setSplitVFO:
            // `S` selected the receive VFO, except on the satellite-mode models.
            if !satellite { hamlibCurrentVFO = .followsSelection }
        default:
            break
        }
    }
}
