import Foundation

extension RigController {

    /// Applies an unsolicited Icom state update to the same cache and event
    /// paths used by explicit controller operations.
    internal func applyIcomAsyncState(_ state: IcomCIVProtocol.AsyncState) async {
        switch state {
        case .frequency(let vfo, let hz):
            await stateCache.store(hz, forKey: "freq_\(vfo)")
            emit(.frequencyChanged(vfo: vfo, hz: hz))
        case .mode(let vfo, let mode):
            await stateCache.store(mode, forKey: "mode_\(vfo)")
            emit(.modeChanged(vfo: vfo, mode: mode))
        case .ptt(let enabled):
            await stateCache.store(enabled, forKey: "ptt")
            emit(.pttChanged(enabled: enabled))
        }
    }
}
