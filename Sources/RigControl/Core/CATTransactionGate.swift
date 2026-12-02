import Foundation

/// Serializes multi-frame CAT operations across actor suspension points.
internal actor CATTransactionGate {
    private var available = true
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// Number of operations waiting for the current transaction to finish.
    var waitingCount: Int { waiters.count }

    func acquire() async {
        if available {
            available = false
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        if let next = waiters.first {
            waiters.removeFirst()
            next.resume()
        } else {
            available = true
        }
    }
}
