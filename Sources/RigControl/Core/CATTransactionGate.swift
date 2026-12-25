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
    /// Set by the current holder through ``onUnkeyQueued(_:)``; cleared on
    /// release.
    private var unkeyQueuedHandler: (@Sendable () -> Void)?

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
                unkeyQueuedHandler?()
            } else {
                waiters.append(continuation)
            }
        }
    }

    /// Lets the current holder hear about an unkey queued behind it: runs
    /// `handler` when one queues before ``release()``, or at once if one is
    /// already waiting. The idle reader cancels its read with it, so an unkey
    /// does not wait for the rest of the read (`IcomCIVProtocol+IdleReader.swift`).
    func onUnkeyQueued(_ handler: @escaping @Sendable () -> Void) {
        if unkeyWaiting {
            handler()
        } else {
            unkeyQueuedHandler = handler
        }
    }

    /// Takes the gate only if it is free, never queueing. The idle reader
    /// (`IcomCIVProtocol+IdleReader.swift`) uses it so it is never ahead of
    /// a command in the queue: a free gate has no waiters.
    func tryAcquire() -> Bool {
        guard available else { return false }
        available = false
        return true
    }

    func release() {
        unkeyQueuedHandler = nil
        if !unkeyWaiters.isEmpty {
            unkeyWaiters.removeFirst().resume()
        } else if !waiters.isEmpty {
            waiters.removeFirst().resume()
        } else {
            available = true
        }
    }

    /// `Task.checkCancellation()`, except while unkeying: an unkey must reach
    /// the radio even from a cancelled task. It runs once, before a
    /// transaction writes; after that the transaction runs to completion
    /// (see ``inTransaction``).
    static func checkCancellation() throws {
        if !unkeying {
            try Task.checkCancellation()
        }
    }

    /// Set while a transaction's operation runs. ``pause(for:)`` then ignores
    /// cancellation.
    ///
    /// A command once written is finished: its reply is read, or it times
    /// out. If cancellation stopped the read, the reply would stay on the port
    /// and the next command would take it as its own; on an IC-7600 the next
    /// one or two commands failed with `invalidResponse` (30 of 30 trials,
    /// bench 2026-12-10), and a MacWinlink gateway tune cancelled by a second
    /// click failed the tune after it. Hamlib's transactions cannot be
    /// cancelled either (`icom_one_transaction`, `frame.c`).
    @TaskLocal static var inTransaction = false

    /// Runs `operation` as a transaction body: cancellation from here on does
    /// not cut short a pause between bytes or commands.
    static func runToCompletion<T>(
        _ operation: () async throws -> T,
        isolation: isolated (any Actor)? = #isolation
    ) async throws -> T {
        try await $inTransaction.withValue(true) {
            try await operation()
        }
    }

    /// `Task.sleep(for:)`, except inside a transaction, where a cancelled
    /// task still waits the full duration instead of throwing.
    static func pause(for duration: Duration) async throws {
        guard inTransaction else {
            try await Task.sleep(for: duration)
            return
        }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: duration)
        if !Task.isCancelled, (try? await Task.sleep(until: deadline, clock: clock)) != nil {
            return
        }
        // A detached task does not inherit the caller's cancellation.
        await Task.detached {
            try? await Task.sleep(until: deadline, clock: clock)
        }.value
    }

    /// ``pause(for:)`` in nanoseconds, for call sites written against
    /// `Task.sleep(nanoseconds:)`.
    static func pause(nanoseconds: UInt64) async throws {
        try await pause(for: .nanoseconds(Int64(clamping: nanoseconds)))
    }
}
