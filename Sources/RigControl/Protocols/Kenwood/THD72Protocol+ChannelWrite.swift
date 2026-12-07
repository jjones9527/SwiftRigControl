import Foundation

// MARK: - Native channel write (thd72_set_channel, thd74_set_channel)
//
// `thd72_set_channel` (thd72.c:1269) is a stub that answers -RIG_EINVAL for every
// input, so the TH-D72 and TH-D72A always answer RPRT -1. `thd74_set_channel`
// (thd74.c:2148) answers -RIG_ENIMPL (RPRT -4) for anything but the TH-D75, so the
// TH-D74 does too. This protocol cannot tell the D74 from the D75, and the D75's own
// write (an `ME` record, with an erase for frequency 0) is not ported, so both answer
// RPRT -4 ("not implemented"), which is the true answer for the D74 and an honest one for the D75.

extension THD72Protocol: SupportsNativeChannelWrite {

    public func writeNativeChannel(_ channel: NativeChannel) async throws {
        switch family {
        case .thd72:
            throw RigError.invalidParameter("The TH-D72 backend cannot write channels")  // thd72.c:1273
        case .thd74:
            throw NativeChannelError.notImplemented  // thd74.c:2157
        }
    }
}
