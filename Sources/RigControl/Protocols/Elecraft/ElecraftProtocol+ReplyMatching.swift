import Foundation

// MARK: - Stale input and wrong-prefix replies (K2, K3, K3S, KX2, KX3)
//
// elecraft.c, k2.c and k3.c reach the radio through `kenwood_transaction`,
// which flushes input before each write (kenwood.c:400-401 at ba5c3640c) and
// reads past a query reply with the wrong prefix (kenwood.c:680-707; see
// `KenwoodReplyMatching.swift`). The K4 is the exception: Hamlib sends its
// queries through `k4_query` (kenwood.c:1175-1215) with its own `ID`-marker
// accounting, which `ElecraftProtocol+CATBoundary.swift` models; the K4 keeps
// that path and gets neither the flush nor the prefix check here.
//
// The K2 (bench-verified at 4800 baud) keeps its timing: the flush adds no
// wait, and a reread happens only when a wrong reply arrives (each read still
// waits `k2CommandDelay` after it, as every K2 read does).

extension ElecraftProtocol: KenwoodReplyMatching {
    /// Whether queries are checked and operations flush first: all but the K4.
    var usesQueryReplyMatching: Bool { model != .k4 }

    /// The Hamlib backend's `.retry`: 10 for the K2 (k2.c:140), 5 for the
    /// K3 family (k3.c:247, 408, 747, 906).
    var wrongReplyRereads: Int { isK2 ? 10 : 5 }

    /// Discards input left on the port before an operation writes, as
    /// `KenwoodProtocol` does; errors are ignored, as Hamlib ignores them.
    func discardStaleInputIfNeeded() async {
        guard usesQueryReplyMatching, await transport.isOpen else { return }
        try? await transport.flush()
    }
}
