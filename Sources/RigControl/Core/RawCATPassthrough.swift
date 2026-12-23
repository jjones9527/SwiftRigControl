import Foundation

// MARK: - Raw CAT passthrough
//
// Access to a protocol's transport inside its own transaction gate, for the
// rigctld bridge's `w` / `W` (Hamlib `send_cmd`). The gate keeps the raw
// bytes from interleaving with the protocol's own polls, as Hamlib's
// `set_transaction_active` does (rigctl_parse.c:6250 at 814b01163).
//
// Not on CATProtocol (CLAUDE.md "Don't widen CATProtocol"): every gated
// protocol actor conforms below, and the in-memory Dummy has no transport
// to reach.

/// How Hamlib's `send_cmd` frames raw bytes for a backend
/// (rigctl_parse.c:6089-6230 at 814b01163).
enum RawCommandFamily: Sendable, Equatable {
    /// `RIG_ICOM` (Xiegu too): hex input, `0xFD` appended, replies
    /// collected frame by frame for the controller address.
    case icom
    /// `RIG_KENWOOD` / `RIG_YAESU` (Elecraft, TH/TM, QMX, truSDX and the
    /// binary Yaesus too): sent as typed, no terminator added.
    case kenwoodOrYaesu
    /// Any other backend: the text is sent with rigctld's `\r` added.
    case text
    /// Hamlib's dummy rig: nothing is sent and the command is echoed.
    case simulated
}

/// A CAT protocol whose transactions are serialised by a ``CATTransactionGate``.
protocol GatedCATProtocol: CATProtocol {
    /// The gate every transaction of this protocol holds.
    var transactionGate: CATTransactionGate { get }

    /// How `send_cmd` frames raw bytes for this protocol's Hamlib backend.
    var rawCommandFamily: RawCommandFamily { get }
}

extension GatedCATProtocol {
    var rawCommandFamily: RawCommandFamily { .kenwoodOrYaesu }

    /// Runs `body` on the transport while holding the protocol's gate.
    /// Once started it runs to completion, like every CAT transaction.
    func withRawTransaction<T: Sendable>(
        _ body: @Sendable (any SerialTransport) async throws -> T
    ) async throws -> T {
        await transactionGate.acquire()
        do {
            try CATTransactionGate.checkCancellation()
            let transport = self.transport
            let result = try await CATTransactionGate.runToCompletion { try await body(transport) }
            await transactionGate.release()
            return result
        } catch {
            await transactionGate.release()
            throw error
        }
    }
}

extension IcomCIVProtocol: GatedCATProtocol {
    var rawCommandFamily: RawCommandFamily { .icom }
}
extension KenwoodProtocol: GatedCATProtocol {}
extension ElecraftProtocol: GatedCATProtocol {}
extension THD72Protocol: GatedCATProtocol {}
extension THFamilyCAT: GatedCATProtocol {}
extension TMFamilyCAT: GatedCATProtocol {}
extension TRUSDXProtocol: GatedCATProtocol {}
extension QRPLabsQMXProtocol: GatedCATProtocol {}
extension HamgeekUSDXProtocol: GatedCATProtocol {}
extension YaesuCATProtocol: GatedCATProtocol {}
extension YaesuFT100CAT: GatedCATProtocol {}
extension YaesuFT1000MPCAT: GatedCATProtocol {}
extension YaesuFT847CAT: GatedCATProtocol {}
extension YaesuPortableCAT: GatedCATProtocol {}
extension TenTecOrionProtocol: GatedCATProtocol {
    var rawCommandFamily: RawCommandFamily { .text }
}
extension TenTecLegacyProtocol: GatedCATProtocol {
    var rawCommandFamily: RawCommandFamily { .text }
}
extension FlexSmartSDRProtocol: GatedCATProtocol {
    var rawCommandFamily: RawCommandFamily { .text }
}
