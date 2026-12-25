import Foundation

// rigctld `V MainA` / `V MainB` / `V SubA` / `V SubB` on the IC-9100 and
// IC-910H, whose VFO cases name VFO A / B on the selected band
// (IcomCIVProtocol+DualVFO). Hamlib's `ic9700_set_vfo` (which both borrow,
// `ic9100.c:256`, `ic910.c:328`) selects the band, then A / B
// (`ic9700.c:594-645` at `ba5c3640c`).

extension RigController {

    /// Selects a band and that band's VFO A / B through
    /// `IcomCIVProtocol.selectBandVFO(band:vfo:)`, and records `vfo` as the
    /// selected VFO, as ``selectVFO(_:)`` does.
    func selectIcomBandVFO(_ icom: IcomCIVProtocol, band: Band, vfo: VFO) async throws {
        guard connected else { throw RigError.notConnected }
        try await icom.selectBandVFO(band: band, vfo: vfo)
        await invalidateVFOStateCache()
        await stateCache.store(vfo, forKey: "selected_vfo")
        emit(.vfoSelected(vfo))
    }
}
