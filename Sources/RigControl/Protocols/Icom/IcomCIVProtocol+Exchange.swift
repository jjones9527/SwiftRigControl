import Foundation

// MARK: - Transaction retry (one CI-V exchange)
//
// Hamlib's `icom_transaction` (`rigs/icom/frame.c:658-697` at `ba5c3640c`)
// runs `icom_one_transaction` (write, echo, reply) and, unless it returned
// RIG_OK, -RIG_ERJCTED (NAK) or -RIG_BUSERROR (`frame.c:677`), sleeps 100 ms and runs it
// again, up to `rigport.retry` more times. The Icom serial models declare
// `.retry = 3` (`ic7100.c:241`, `ic7600.c:201`, `ic9700.c:237`, and every
// other model file this library drives), so a command is written at most
// four times. The ID-5100 declares 0 (`id5100.c:375`); the LAN models
// (`ic9700net.c`, `ic705net.c`, ...) declare none, so 0, and their session
// resends lost UDP packets itself. Hamlib turns retries off while it opens
// the rig (`rig.c:2151-2152`, `icom.c:1076`) and for power on/off and the
// power probe (`icom.c:8421`, `8640`).
//
// Here `sendFrame` opens an exchange and `receiveFrame` closes it, so every
// `sendFrame` + `receiveFrame` pair is retried without changing call sites.
// What each failure of one try maps to (IcomCIVProtocol+Receive.swift):
//
// | Here                                   | Hamlib            | Retried |
// | -------------------------------------- | ----------------- | ------- |
// | NAK frame returned to the caller       | -RIG_ERJCTED      | no      |
// | `.busy` (collision byte)               | -RIG_BUSBUSY      | yes     |
// | `.invalidResponse` (garbled frame)     | -RIG_EPROTO       | yes     |
// | `.timeout` after the echo, or no echo  | -RIG_ETIMEOUT     | yes     |
// |   expected (a set whose ACK was lost   |                   |         |
// |   is written again, as Hamlib does)    |                   |         |
// | `.timeout` waiting for the echo on a   | -RIG_BUSERROR     | no      |
// |   link that echoes                     |                   |         |
//
// Divergences, each with its reason:
// - Port failures (`.serialPortError`, `.notConnected`) are not retried;
//   Hamlib retries -RIG_EIO too. They mean the port went away, which the
//   controller's health monitor and reconnect handle.
// - Before a resend the port is flushed (on every model, not only the IC-7100
//   as `frame.c:284-287` does) and the idle reader's partial frame dropped, so
//   a late reply to the failed try is not read as the reply to the resend.
//   CI-V carries no sequence number; an ACK arriving after the flush still
//   cannot be told apart.
// - No pause after the last try (Hamlib sleeps 100 ms before giving up).
// - A queued unkey or a cancelled task ends the retries, as the collision
//   resends already do for the unkey (pre-v1.5.0 review I1). Nothing is
//   outstanding between tries, so stopping there leaves no reply behind.

/// Retry state for one CI-V exchange; see `IcomCIVProtocol+Exchange.swift`.
internal struct IcomExchangeRetry: Sendable {
    /// Tries after the first (Hamlib `rigport.retry`).
    var retries: Int
    /// Pause before each resend (`hl_usleep(100 * 1000)`, `frame.c:686`).
    var delay: Duration = .milliseconds(100)
    /// Depth of ``IcomCIVProtocol/withoutExchangeRetries(_:)`` scopes.
    var suspended = 0
    /// Set by `sendFrame`, cleared by `receiveFrame`: whether `lastSentFrame`
    /// is still waiting for its reply, so a retry never resends a frame that
    /// belongs to an exchange already finished.
    var replyPending = false
}

/// A try that ended the way Hamlib does not retry.
internal enum IcomExchangeFailure: Error {
    /// No echo of our command on a link that echoes (-RIG_BUSERROR).
    case echoMissing
}

extension IcomCIVProtocol {

    /// Hamlib's `rigport.retry` for `model` on `transport`.
    nonisolated static func hamlibTransactionRetries(
        for model: IcomRadioModel, transport: any SerialTransport
    ) -> Int {
        if transport is IcomLANTransport { return 0 }
        return model == .id5100 ? 0 : 3
    }

    /// Receives the reply to the frame `sendFrame` just wrote, writing the
    /// frame again when a try fails the way Hamlib's `icom_transaction`
    /// retries (see the table at the top of this file).
    ///
    /// - Returns: The reply (an ACK, a NAK, or data).
    /// - Throws: The last try's error: `.busy`, `.invalidResponse` or
    ///   `.timeout`; a port error; or `CancellationError` when the task was
    ///   cancelled between tries.
    internal func receiveFrame() async throws -> CIVFrame {
        var retriesLeft = exchangeRetry.replyPending && exchangeRetry.suspended == 0
            ? exchangeRetry.retries : 0
        exchangeRetry.replyPending = false
        defer { exchangeRetry.replyPending = false }
        while true {
            do {
                return try await receiveOneReply()
            } catch IcomExchangeFailure.echoMissing {
                throw RigError.timeout
            } catch let error as RigError where Self.isRetriedByHamlib(error) {
                guard retriesLeft > 0, let resend = lastSentFrame,
                      await !transactionGate.unkeyWaiting else { throw error }
                retriesLeft -= 1
                try await CATTransactionGate.pause(for: exchangeRetry.delay)
                try CATTransactionGate.checkCancellation()
                if !commandSet.requiresPreTransactionFlush {
                    try await transport.flush()   // `sendFrame` flushes otherwise.
                }
                asyncReception.carry.removeAll()
                try await sendFrame(resend)
            }
        }
    }

    /// Runs `operation` with transaction retries off, as Hamlib does by
    /// setting `rigport.retry` to 0 around it.
    internal func withoutExchangeRetries<T: Sendable>(
        _ operation: () async throws -> T
    ) async throws -> T {
        exchangeRetry.suspended += 1
        defer { exchangeRetry.suspended -= 1 }
        return try await operation()
    }

    private static func isRetriedByHamlib(_ error: RigError) -> Bool {
        switch error {
        case .busy, .invalidResponse, .timeout: return true
        default: return false
        }
    }

    /// Test hook: the number of tries after the first.
    internal func setExchangeRetries(_ retries: Int) { exchangeRetry.retries = retries }

    /// Test hook: the pause before a resend.
    internal func setExchangeRetryDelay(_ delay: Duration) { exchangeRetry.delay = delay }

    /// Test hook: the reply timeout.
    internal func setResponseTimeout(_ timeout: TimeInterval) { responseTimeout = timeout }
}
