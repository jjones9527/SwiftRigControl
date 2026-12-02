/// Verified command paths for Kenwood split operation.
///
/// Profiles describe split commands independently of tone tables and meter
/// formats. Select a profile only when the model's backend or command manual
/// establishes that path. Unmapped adapters retain ``legacyFT`` behavior.
public enum KenwoodSplitProfile: Sendable, Equatable {
    /// Existing FT-only setter and IF status path for unaudited adapters.
    case legacyFT
    /// FR0 then FT1/FT0 setters, with IF status readback.
    case frFT
    /// TS-480HX/SAT: FR/FT routing; IF split flag also supports memory state.
    case ts480
    /// TS-940S: SP1/SP0 split toggles, with IF status readback.
    case sp
    /// TS-570D/S: FR0 clears split; enable adds FT1. Status compares FR/FT.
    case ts570
    /// TS-890S: FR/FT setters and independent FT/TB status readback.
    case ts890
    /// TS-990S: CB Main/Sub selection and TB split commands.
    case ts990

    static func inferred(model: KenwoodReceiverSettingsModel?, levels: KenwoodLevelProfile) -> Self {
        // Preserve the established TS-990 custom-adapter default. New models
        // must opt in; sharing a level profile does not enable FR/FT routing.
        if levels.txMeterStyle == .ts990 { return .ts990 }
        switch model {
        case .ts590s, .ts590sg, .ts2000, .ts850s, .ts870s: return .frFT
        case .ts570d, .ts570s: return .ts570
        case .ts890s: return .ts890
        case .ts990s: return .ts990
        default: return .legacyFT
        }
    }
}
