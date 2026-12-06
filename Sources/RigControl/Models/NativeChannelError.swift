/// A refusal a backend's own `get_channel` makes before or instead of reading,
/// reported by rigctld as the Hamlib code it stands for.
public enum NativeChannelError: Error, Sendable, Equatable {
    /// `RIG_ENIMPL` (RPRT -4): for example `th_get_channel` for a VFO target.
    case notImplemented
    /// `RIG_ECONF` (RPRT -2): the channel is not in the radio's chan_list.
    case invalidConfiguration
}
