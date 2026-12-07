import Foundation

/// Serializes multi-frame CAT operations across actor suspension points.
///
/// Waiters are served first in, first out, except unkeys: a transaction
/// started while ``unkeying`` is set goes ahead of every queued transaction
/// and runs even if its task was cancelled. Without that, a transmitter could
/// stay keyed behind queued status reads (each up to its reply timeout), and
/// an application that unkeys from a cancelled task's cleanup would send
/// nothing. v1.2.17 had no gate and wrote the unkey at once.
internal actor CATTransactionGate {
    /// Set by ``RigController/setPTT(_:)`` while it unkeys.
    @TaskLocal static var unkeying = false

    private var available = true
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var unkeyWaiters: [CheckedContinuation<Void, Never>] = []

    /// Number of operations waiting for the current transaction to finish.
    var waitingCount: Int { waiters.count + unkeyWaiters.count }

    /// Whether an unkey is waiting. A transaction that would otherwise keep
    /// the gate for a long time (Icom collision resends) gives up instead.
    var unkeyWaiting: Bool { !unkeyWaiters.isEmpty }

    func acquire() async {
        if available {
            available = false
            return
        }
        let urgent = Self.unkeying
        await withCheckedContinuation { continuation in
            if urgent {
                unkeyWaiters.append(continuation)
            } else {
                waiters.append(continuation)
            }
        }
    }

    func release() {
        if !unkeyWaiters.isEmpty {
            unkeyWaiters.removeFirst().resume()
        } else if !waiters.isEmpty {
            waiters.removeFirst().resume()
        } else {
            available = true
        }
    }

    /// `Task.checkCancellation()`, except while unkeying: an unkey must reach
    /// the radio even from a cancelled task. Reads inside the transaction
    /// still honour cancellation.
    static func checkCancellation() throws {
        if !unkeying {
            try Task.checkCancellation()
        }
    }
}
