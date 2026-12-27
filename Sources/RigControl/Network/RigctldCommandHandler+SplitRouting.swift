import Foundation

// MARK: - `s` from Hamlib's split cache, and `X` turning split on
//
// Hamlib publishes the split state and TX VFO to its cache whenever split is
// set or read (`rig_set_split_routing_state`, `cache.c:1280-1293` at
// `ba5c3640c`), and `rig_get_split_vfo_unlocked` answers from that cache
// without I/O when (`rig.c:6795-6815`):
//
// - the backend has no `get_split_vfo` (cache only): always, and before any
//   `S` the cache holds split off with no TX VFO, which rigctld prints as
//   `0` / `None`. Measured with rigctl against an ACK CI-V fake (2026-12-26):
//   IC-7200 `s` before any `S` is `0 None` with no bytes sent (the fake
//   answered `0F` with split on), `S 0 VFOA` then `s` `0 VFOA`. The Icoms here
//   are ``cacheOnlySplitVFOModels``; the dummy's own `dummy_get_split_vfo`
//   answers its private state, which starts at `RIG_VFO_NONE` too
//   (`dummy.c:1250`; rigctl `-m 1`: `0 None`, `1 VFOB` after `X USB 0`).
// - otherwise, within the cache timeout (1000 ms, `cache.c:92`) of the last
//   publish. IC-7300 on the fake: `S 0 VFOA`, `s` is `0 VFOA` with no `0F`;
//   `I 14100000`, `s` is `1 VFOB` with no `0F`.
//
// What is published: `S` the requested TX VFO after `vfo_fixup`
// (`rig.c:6584-6612`): VFOA / VFOB on A / B radios, Main / Sub on the Icoms
// with only Main / Sub (``publishedSplitVFOName(_:)``). Measured on the fake:
// IC-7300 `S 1 Sub` then `s` `1 VFOB`, `S 0 VFOB` `0 VFOB`; IC-7600 `S 1 VFOB`
// `1 Sub`, `S 0 Main` `0 Main`. `s` from the radio publishes what it read.
// `I` and `X` turning split on publish the other VFO
// (`vfo_fixup(RIG_VFO_OTHER)`, `misc.c:2224-2244`).
//
// `X` with the cached split off (or unknown: Hamlib's cache starts off) turns
// split on before the mode write (`rig_set_split_mode`, `rig.c:5844-5859`), as
// `I` does: here through the `S 1 <other VFO>` path, so the satellite Icoms
// send their satellite-mode read first as Hamlib does (IC-9700 `X USB 0` with
// satellite mode off: `16 5A`, `0F 01`, then the mode). The K3 / K3S write the
// mode first and then turn split on (`rig.c:5822-5840`; simulator: `MD$2;`
// ... `FT1;`), and the K4 only writes VFO B's mode (`rig.c:5812-5820`). The
// IC-9100 differs: Hamlib's `X` there sends `0F 01` and then fails
// (`ic9700_set_vfo` refuses `RIG_VFO_OTHER`, `ic9700.c:558-576`); we write the
// mode after split on. Until 2026-12-26 `X` left split as it was.
//
// `S` repeating the cached split and TX VFO, with the receive VFO current,
// sends nothing and publishes nothing, so the cache time is not refreshed
// ("split already on, ignoring", `rig.c:6628-6636`). The cache compared is
// the last split and TX VFO published, of any age; the TX VFO after
// `vfo_fixup`. Measured, one rigctl process: IC-7300 `S 1 VFOB` twice, the
// second sends nothing, `S 0 VFOA` twice the same; also TS-590SG, TS-890S,
// FT-991, FTDX-101D, FT-710, KX3, FT-857 (``repeatsCachedSplit(enabled:transmit:)``).
// The K3 / K3S (fixed split, `rig.c:6509-6524`) and K4 (`rig.c:6527-6537`)
// return before the check and send every time; so does `S 0` on the
// satellite-mode Icoms, whose published TX VFO is the current one
// (IC-9700 / IC-9100: `16 5A`, `0F 00` each time). With another VFO
// selected in between we send again, as the FT-991 and FTDX-101D do;
// Kenwood's own check (`kenwood.c:2165-2174`) then sends nothing.
//
// Not modelled (Hamlib `ba5c3640c`):
// - The FT-857, FT-897, FT-100 and TT-550 read split but print the cached TX
//   VFO; SmartSDR / truSDX; cache invalidation by `rig_invalidate_cache` and
//   `VFO_ALL` writes (`cache.c:520`, `573`, `1248`); `I` / `X` with PTT on.
// - Outside Icom, `X` / `I` with VFO B selected publish VFO A but turn split
//   on with VFO B as TX (the reverse split is Icom-only here).
//
// `currVFO` / `otherVFO` before Hamlib knows the current VFO, and the
// satellite-mode Icoms publishing the current VFO for `S 0`:
// RigctldCommandHandler+HamlibCurrentVFO.
//
// Measured differential (rigctl vs HamlibDiffClient on the ACK CI-V fake,
// 2026-12-26): IC-7300 `X USB 0` both send `0F 01` first (Hamlib then its
// `26 01` reads, then `26 01 01 00 01`); IC-7200 both `0F 01` first, then
// Hamlib fails selecting `otherVFO` and sends `0F 00`, where we exchange,
// write and exchange back as before.

/// The split state and TX VFO name Hamlib publishes to its cache, and when.
struct SplitRoutingEntry: Sendable, Equatable {
    let enabled: Bool
    let transmit: String
    let published: ContinuousClock.Instant
}

extension RigctldCommandHandler {

    /// Icom-family catalog radios whose Hamlib caps have no `get_split_vfo`
    /// (`ic7000.c:399`, `ic7200.c:293`, `ic746.c:598`, `ic756.c:285`, `462`,
    /// `709`, `1161`; none in `ic706.c` for the IC-706 / IC-706MkII or in `ic910.c`; `xiegu.c:710`,
    /// `886`; `ba5c3640c`).
    static let cacheOnlySplitVFOModels: Set<String> = [
        "Icom IC-7000", "Icom IC-7200", "Icom IC-746PRO", "Icom IC-756", "Icom IC-756PRO",
        "Icom IC-756PROII", "Icom IC-756PROIII", "Icom IC-706", "Icom IC-706MKII", "Icom IC-910H",
        "Xiegu X6100", "Xiegu X6200",
    ]

    /// Whether `s` never reads the radio, as Hamlib for these backends.
    func answersSplitVFOFromCacheOnly() async -> Bool {
        if await rigController.rawProtocol is DummyCATProtocol { return true }
        return Self.cacheOnlySplitVFOModels.contains(rigController.radio.fullName)
    }

    /// `s` from the cache: always on cache-only backends (`0 None` before
    /// anything was published), else within ``splitRoutingWindow``.
    func cachedSplitVFOResponse(for command: RigctldCommand) async -> RigctldResponse? {
        guard case .getSplitVFO = command, await rigController.capabilities.hasSplit else { return nil }
        if await answersSplitVFOFromCacheOnly() {
            return .splitVFO(enabled: splitRouting?.enabled ?? false, txVFO: splitRouting?.transmit ?? "None",
                             command: command)
        }
        guard let entry = splitRouting, entry.published.duration(to: .now) < splitRoutingWindow else { return nil }
        return .splitVFO(enabled: entry.enabled, txVFO: entry.transmit, command: command)
    }

    /// Sets ``splitRoutingWindow``: `.zero` makes `s` read the radio every
    /// time outside the cache-only backends (Hamlib `cache_timeout=0`).
    func setSplitRoutingWindow(_ window: Duration) { splitRoutingWindow = window }

    /// Records a published split state and TX VFO. `refresh: false` keeps the
    /// cache time when nothing changed (Hamlib's ignored repeat of `S`).
    func publishSplitRouting(enabled: Bool, transmit: String, refresh: Bool = true) {
        cachedSplit = enabled
        if !refresh, let entry = splitRouting, entry.enabled == enabled, entry.transmit == transmit { return }
        splitRouting = SplitRoutingEntry(enabled: enabled, transmit: transmit, published: .now)
    }

    /// `vfo` as Hamlib's `vfo_fixup` names it on this radio: unchanged on the
    /// satellite-mode Icoms (`rig.c:6539-6580`), Main / Sub on radios whose
    /// Hamlib VFO list is Main / Sub only (``usesMainSubVFONamesOnly()``),
    /// VFOA / VFOB elsewhere (`misc.c:2252-2293`).
    func publishedSplitVFOName(_ vfo: VFO) async -> String {
        let first = vfo == .a || vfo == .main
        if let icom = await rigController.rawProtocol as? IcomCIVProtocol,
           Self.icomSatelliteModeSplitModels.contains(icom.radioModel) {
            return vfo.rigctldName
        }
        if await usesMainSubVFONamesOnly() { return (first ? VFO.main : VFO.sub).rigctldName }
        return (first ? VFO.a : VFO.b).rigctldName
    }

    /// Radios whose Hamlib VFO list has Main / Sub and no A / B
    /// (`VFO_HAS_MAIN_SUB_ONLY`), so `vfo_fixup` names VFO B `Sub`:
    /// - Icoms whose VFO A select is the Main band (`07 D0`): IC-7600,
    ///   IC-7610, ... (simic7600 `S 1 VFOB`, `s`: `1 Sub`).
    /// - FTDX-101D / FTDX-101MP (`FTDX101_VFO_ALL`, `ftdx101.h:32`) and FTX-1
    ///   (`ftx1.c:1043-1047`): simftdx101 as FTDX-101D, `S 1 VFOB`, `s` in one
    ///   rigctl session is `1 Sub` from the cache, `S 0 VFOA`, `s` `0 Main`.
    /// - FT-847 / FT-847UNI (`FT847_VFOS`, `ft847.c:342`).
    func usesMainSubVFONamesOnly() async -> Bool {
        let proto = await rigController.rawProtocol
        if let icom = proto as? IcomCIVProtocol {
            return await icom.vfoSelectCommand(.a)?.data == [CIVFrame.VFOSelect.main]
        }
        if let yaesu = proto as? YaesuCATProtocol {
            return [.ftdx101d, .ftdx101mp, .ftx1].contains(yaesu.receiverSettingsModel)
        }
        return proto is YaesuFT847CAT
    }

    /// Whether `S enabled transmit` repeats the cached split state with the
    /// receive VFO current, which Hamlib ignores (`rig.c:6628-6636`).
    func repeatsCachedSplit(enabled: Bool, transmit: VFO) async -> Bool {
        guard let entry = splitRouting, entry.enabled == enabled,
              entry.transmit == (await publishedSplitVFOName(transmit)) else { return false }
        let proto = await rigController.rawProtocol
        if let elecraft = proto as? ElecraftProtocol, [.k3, .k3S, .k4].contains(elecraft.model) { return false }
        // The satellite-mode Icoms pass the current VFO as the receive VFO.
        if let icom = proto as? IcomCIVProtocol, Self.icomSatelliteModeSplitModels.contains(icom.radioModel) {
            return true
        }
        // `currVFO` is never the receive VFO (A / B or Main / Sub here).
        guard await hamlibCurrentVFOName() == nil else { return false }
        let transmitFirst = transmit == .a || transmit == .main
        let receiveFirst = enabled ? !transmitFirst : transmitFirst
        let current = await rigController.lastSelectedVFO()
        return (current == .a || current == .main) == receiveFirst
    }

    /// The VFO other than the last selected one (`RIG_VFO_OTHER`).
    func otherSplitVFO() async -> VFO {
        switch await rigController.lastSelectedVFO() {
        case .a: return .b
        case .b: return .a
        case .main: return .sub
        case .sub: return .main
        }
    }

    /// Turns split on before `X` writes the TX mode, as Hamlib does with its
    /// cached split off. Returns a failed response to send instead, or `nil`.
    func turnSplitOnForSplitMode() async throws -> RigctldResponse? {
        var other = await otherSplitVFO()
        if let icom = await rigController.rawProtocol as? IcomCIVProtocol {
            // Main / Sub as TX would switch satellite mode on there
            // (RigctldCommandHandler+SatelliteSplit). Hamlib's does not: the
            // IC-9700 keeps `otherVFO` (`misc.c:2172-2186`) and the IC-9100's
            // current VFO is A / B (`misc.c:2252-2293`; measured `X USB 0`:
            // `16 5A`, `0F 01`, no `16 5A 01`). So use A / B.
            if Self.icomSatelliteModeSplitModels.contains(icom.radioModel), other == .main || other == .sub {
                other = .b
            }
            let response = try await executeSplitCommand(.setSplitVFO(enabled: true, txVFO: other.rigctldName))
            if response.returnCode != .ok { return response }
        } else {
            try await rigController.setSplit(true)
        }
        let name = await publishedSplitVFOName(other)
        publishSplitRouting(enabled: true, transmit: await hamlibOtherVFOName() ?? name)
        return nil
    }

    /// The K3 / K3S: split on with VFO B as TX after the mode write
    /// (`rig_set_split_vfo(rig, RIG_VFO_A, RIG_SPLIT_ON, RIG_VFO_B)`), skipped
    /// when the cache already holds it.
    func turnK3SplitOnAfterSplitMode() async throws {
        let transmit = VFO.b.rigctldName
        if cachedSplit == true, splitRouting?.transmit == transmit { return }
        try await rigController.setSplit(true)
        publishSplitRouting(enabled: true, transmit: transmit)
    }
}
