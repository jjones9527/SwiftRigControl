import Foundation

// rigctld `V MainA` / `V MainB` / `V SubA` / `V SubB` on the IC-9100,
// IC-910H and IC-9700 (outside satellite mode). On the first two the VFO
// cases name VFO A / B on the selected band (IcomCIVProtocol+DualVFO). Hamlib's `ic9700_set_vfo` (which both borrow,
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
        // What the protocol now restores to: `vfo`, or `.sub` for the
        // IC-9700's Sub band (IcomCIVProtocol+DualVFO).
        let selected = await icom.currentVFO
        await stateCache.store(selected, forKey: "selected_vfo")
        emit(.vfoSelected(selected))
    }
}
