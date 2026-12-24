import Foundation

extension RigController {

    /// Applies an unsolicited Icom state update to the same cache and event
    /// paths used by explicit controller operations.
    ///
    /// Transceive frequency and mode frames carry no VFO: they report the
    /// VFO the operator is on, which the front panel can change without the
    /// controller knowing. Hamlib fires them for `RIG_VFO_CURR`
    /// (`icom_process_async_frame`, `rigs/icom/icom.c:9732-9764`, Hamlib
    /// `ba5c3640c`) and notes there is "no way to tell which VFO we're on"
    /// (`src/event.c:824-825`). So they drop every cached frequency or mode
    /// rather than being stored under a guessed VFO name (they used to be
    /// stored as VFO A, which with VFO B selected returned B's dial for A),
    /// and the event names the last selected VFO.
    internal func applyIcomAsyncState(_ state: IcomCIVProtocol.AsyncState) async {
        switch state {
        case .frequency(_, let hz):
            let vfo = await lastSelectedVFO()
            await invalidateFrequencyCache()
            await notePublishedFrequency(hz, vfo: vfo)
            emit(.frequencyChanged(vfo: vfo, hz: hz))
        case .mode(_, let mode):
            let vfo = await lastSelectedVFO()
            await invalidateModeCache()
            await notePublishedMode(mode, vfo: vfo)
            emit(.modeChanged(vfo: vfo, mode: mode))
        case .ptt(let enabled):
            await stateCache.store(enabled, forKey: "ptt")
            emit(.pttChanged(enabled: enabled))
        }
    }
}
