import Foundation

// MARK: - Overlap-aware cache invalidation
//
// Frequency and mode are cached per VFO name (`freq_<vfo>`, `mode_<vfo>`),
// but the names overlap on real radios: on the IC-9700 `.a` is the selected
// band's selected VFO (`25 00`) and `.main` is the Main band's current VFO
// (`07 D0` + `03`); on Kenwood `.a` and `.main` are both `FA`; after
// `selectVFO(.sub)` on the IC-9700, `.a` is the Sub band's VFO A. A write
// through one name, or a selection, can change what another name reads.
//
// Hamlib's cache invalidates every overlapping entry on an update
// (`route_independent_cache`, `src/cache.c:171-245`), every relative entry
// on a VFO selection (`rig_publish_routing_state_locked`,
// `src/cache.c:1076-1081`), and the VFO entries after a toggle or exchange
// (`rig_vfo_op`, `src/rig.c:7831-7835`), Hamlib `ba5c3640c`. We do the same
// coarsely: any frequency write drops every cached frequency, any mode write
// every cached mode, and anything that moves the selection drops both plus
// the settings read from whichever receiver is selected. The cache only
// lives 0.5 s, so the cost is one extra read.
//
// The poller compares against its own baseline (`polled_freq_<vfo>`,
// `polled_mode_<vfo>`), not these entries, so invalidating them does not
// make it report a VFO that did not change.

extension RigController {

    /// Settings whose read commands act on the selected VFO or receiver,
    /// so a selection change can change their value.
    static let receiverScopedCacheKeys = [
        "signal_strength", "agc_speed", "noise_blanker", "noise_reduction",
        "if_filter", "rit_state", "xit_state", "af_gain", "rf_gain",
        "squelch", "preamp", "attenuator",
    ]

    /// Drops the cached frequency of every VFO name.
    func invalidateFrequencyCache() async {
        await stateCache.invalidate(keysWithPrefix: "freq_")
    }

    /// Drops the cached mode of every VFO name, and the IF filter a mode
    /// write can change (Hamlib updates mode and width together).
    func invalidateModeCache() async {
        await stateCache.invalidate(keysWithPrefix: "mode_")
        await stateCache.invalidate("if_filter")
    }

    /// Drops everything a VFO selection or VFO operation can change:
    /// every cached frequency and mode, and the receiver-scoped settings.
    func invalidateVFOStateCache() async {
        await invalidateFrequencyCache()
        await invalidateModeCache()
        for key in Self.receiverScopedCacheKeys {
            await stateCache.invalidate(key)
        }
    }

    /// Records a frequency already reported through ``events`` so the
    /// poller does not report it again for `vfo`.
    func notePublishedFrequency(_ hz: UInt64, vfo: VFO) async {
        await stateCache.store(hz, forKey: "polled_freq_\(vfo)")
    }

    /// Records a mode already reported through ``events`` so the poller
    /// does not report it again for `vfo`.
    func notePublishedMode(_ mode: Mode, vfo: VFO) async {
        await stateCache.store(mode, forKey: "polled_mode_\(vfo)")
    }
}
