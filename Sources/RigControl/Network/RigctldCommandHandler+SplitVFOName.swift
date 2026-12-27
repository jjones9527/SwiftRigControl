import Foundation

// MARK: - `s` (get_split_vfo) TX VFO on the generic path
//
// rigctld prints whatever TX VFO the backend's get_split_vfo reports
// (`rigctl_parse.c:4183-4210` at ba5c3640c). Within the cache window it
// returns the split state and TX VFO last set instead
// (`rig_get_split_vfo_unlocked`, `src/rig.c:6795-6815`), which `S 1 VFOB` /
// `S 0 VFOA` make VFOB / VFOA, as the old literal did. Outside it (WSJT-X's
// once-a-second poll), each backend answers differently; measured with
// `--set-conf=cache_timeout=0` on the simulators:
//
// - Icom models whose caps use icom_get_split_vfo (``icomSplitVFOReaders``):
//   the current VFO when split is off, the other one when it is on
//   (`icom_get_split_vfos_from_snapshot`, `icom.c:5888-5975`). simic7100:
//   after `V VFOB`, `s` is `0 VFOB`; the literal answered `0 VFOA`. The
//   other Icoms have no get_split_vfo (cache only: IC-7000, IC-7200,
//   IC-746PRO, IC-756 family, X6100, X6200, ...), icom_mem_get_split_vfo
//   (IC-706MKIIG, IC-718, IC-7410, IC-746: -RIG_ENAVAIL outside memory mode)
//   or icf8101_get_split_vfo, and keep the literal.
// - FT-847, FT-847UNI, mcHF: always `Sub` (`ft847_get_split_vfo`,
//   `ft847.c:1520-1529`); simft847 answers `0 Sub`.
// - FT-817, FT-818: VFOA in receive, VFOB while transmitting
//   (`ft817_get_split_vfo`, `ft817.c:1017-1037`). The PTT state here is the
//   last one the controller knows (no extra read).
// - TT-538 Jupiter: always VFOA (`tt538_get_split_vfo`, `jupiter.c:514`).
//
// - FT-857, FT-897, FT-100, TT-550 (``cachedSplitTXVFOModels``): the
//   backend reads split only and leaves the TX VFO alone
//   (`ft857.c:873-904`, `ft897.c:1260-1290`, `ft100.c:1114-1133`,
//   `tt550.c:1431-1438`), so Hamlib prints the TX VFO last published
//   (`rig_get_cache_split`, `rig.c:6793`): `None` before any `S` / `I` /
//   `X`. Measured with one rigctl process against simft897 (which always
//   reads split off), 2026-12-27: `s` is `0 None`; after `S 1 VFOB` and 2 s,
//   `0 VFOB`; after `S 0 VFOA`, `0 VFOA`; after `I 14100000` or `X USB 0`,
//   `0 VFOB`. Until 2026-12-27 we printed VFOB / VFOA by the split read.
//
// Not modelled: the SmartSDR, truSDX and dummy backends have no
// get_split_vfo at all (cache only) and keep the literal. Satellite mode on
// the IC-9100 / IC-9700, where Hamlib reports Sub, is in
// RigctldCommandHandler+SatelliteSplitWrites. `currVFO` / `otherVFO` before
// Hamlib knows the current VFO, and the IC-9700's `otherVFO` (vfo_fixup
// returns RIG_VFO_OTHER unchanged for that model, `misc.c:2172-2186`):
// RigctldCommandHandler+HamlibCurrentVFO.

extension RigctldCommandHandler {

    /// Catalog Icom-family radios whose Hamlib caps set
    /// `.get_split_vfo = icom_get_split_vfo` (ic2730.c, ic705.c, ic7100.c,
    /// ic7300.c, ic7600.c, ic7610.c, ic7700.c, ic7760.c, ic7800.c, ic785x.c,
    /// ic905.c, ic9100.c, ic9700.c; xiegu.c:1080 for the G90; ba5c3640c).
    static let icomSplitVFOReaders: Set<String> = [
        "Icom IC-2730", "Icom IC-705", "Icom IC-7100", "Icom IC-7300", "Icom IC-7300MK2",
        "Icom IC-7600", "Icom IC-7610", "Icom IC-7700", "Icom IC-7760", "Icom IC-7800",
        "Icom IC-7850", "Icom IC-7851", "Icom IC-905", "Icom IC-9100", "Icom IC-9700", "Xiegu G90",
    ]

    /// Catalog radios whose Hamlib `get_split_vfo` reads split only, so `s`
    /// prints the cached TX VFO (Hamlib FT-857 also serves our FT-857D).
    static let cachedSplitTXVFOModels: Set<String> = [
        "Yaesu FT-857", "Yaesu FT-857D", "Yaesu FT-897", "Yaesu FT-897D", "Yaesu FT-100",
        "Ten-Tec Pegasus (TT-550)",
    ]

    /// The TX VFO `s` reports on the generic path (radios without their own
    /// split routing read), for split `enabled`.
    func genericSplitTXVFOName(enabled: Bool) async -> String {
        let proto = await rigController.rawProtocol
        let name = rigController.radio.fullName
        if let icom = proto as? IcomCIVProtocol, Self.icomSplitVFOReaders.contains(name) {
            // Sub in satellite mode (RigctldCommandHandler+SatelliteSplitWrites).
            if let satellite = await satelliteModeSplitTXVFOName(icom) { return satellite }
            // `currVFO` / `otherVFO` (RigctldCommandHandler+HamlibCurrentVFO).
            let named = await hamlibCurrentVFOName()
            let current = await icom.currentVFO
            guard enabled else { return named ?? current.rigctldName }
            // Split on: the TX VFO last published, sticky across reads, else
            // the other one (`icom.c:5896-5911`). simic7300-like fake whose
            // `0F` answers off then on: `V VFOA`, `s`, `s` is `0 VFOA`, then
            // `1 VFOA`; `I 14100000` then `s` with split on `1 otherVFO`.
            if let published = splitRouting?.transmit, !["currVFO", "None"].contains(published) {
                return published
            }
            if let other = await hamlibOtherVFOName() { return other }
            switch current {
            case .a: return VFO.b.rigctldName
            case .b: return VFO.a.rigctldName
            case .main: return VFO.sub.rigctldName
            case .sub: return VFO.main.rigctldName
            }
        }
        if proto is YaesuFT847CAT { return VFO.sub.rigctldName }
        if ["Yaesu FT-817", "Yaesu FT-818"].contains(name) {
            return await rigController.lastKnownPTT ? VFO.b.rigctldName : VFO.a.rigctldName
        }
        if name == "Ten-Tec Jupiter (TT-538)" { return VFO.a.rigctldName }
        if Self.cachedSplitTXVFOModels.contains(name) { return splitRouting?.transmit ?? "None" }
        return enabled ? VFO.b.rigctldName : VFO.a.rigctldName
    }

    /// Icom models whose Hamlib caps have `RIG_FUNC_SATMODE` in
    /// `has_get_func`: `rig_set_split_vfo` leaves their RX VFO alone
    /// (`rig.c:6539-6582`), so `S 1 VFOA` is `0F 01` with no select.
    static let icomSatelliteModeSplitModels: Set<IcomRadioModel> = [.ic9700, .ic9100, .ic910h]

    /// `S 1 VFOA` / `S 1 Main` on an Icom, before `0F 01`. Hamlib
    /// `ba5c3640c`, measured with rigctl against the simulators and a CI-V
    /// fake (2026-12-25):
    ///
    /// - Satellite-mode models (IC-9700, IC-9100, IC-910H): `16 5A` (`1A 07`
    ///   on the IC-910H), `0F 01`, with Main / VFO A or Sub selected
    ///   (simic9700 `S 1 VFOA`). We send the same, as for `S 1 VFOB`; the
    ///   satellite-mode read and switch come first
    ///   (RigctldCommandHandler+SatelliteSplit), so a Main / Sub TX VFO never
    ///   reaches here.
    /// - Every other Icom: a reverse split. `rig_set_split_vfo` makes the RX
    ///   VFO the other one (`rig.c:6585-6610`) and `icom_set_split_vfo`
    ///   selects it when it is not the current VFO (`icom.c:6972-6981`):
    ///   after `V VFOA`, `S 1 VFOA` is `07 01`, `0F 01` on simic7300,
    ///   simic705, simic7100 (and the IC-7300MK2, IC-7700, IC-7200, IC-7000,
    ///   IC-746PRO, IC-7410, IC-718 on the fake), `07 D1`, `0F 01` on
    ///   simic7600, simic7610 (and the IC-7760, IC-785x, IC-7800,
    ///   IC-756PROIII). Hamlib also reads the frequency after its select
    ///   (`25 00` / `03`), as it does for `V`; we do not, as for `V`.
    ///   With B / Sub already selected only `0F 01` is sent.
    ///
    /// Until wave 5 every Icom except the IC-9100 / IC-910H answered `RPRT -11`.
    func prepareIcomSplit(_ icom: IcomCIVProtocol, transmit: VFO) async throws {
        if Self.icomSatelliteModeSplitModels.contains(icom.radioModel) { return }
        let receive: VFO = transmit == .main ? .sub : .b
        if await icom.selectsSameVFO(await rigController.lastSelectedVFO(), receive) { return }
        try await rigController.selectVFO(receive)
    }
}
