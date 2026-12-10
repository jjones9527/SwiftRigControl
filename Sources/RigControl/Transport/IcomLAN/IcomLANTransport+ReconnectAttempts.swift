import Foundation

// MARK: - Reconnect diagnostics
//
// On the 2026-12-09 bench an IC-9700 with `autoReconnect` came back about
// 1.5 minutes after its network cable was replugged, where the retry schedule
// (1, 2, 4, 8, 16, then 30 s) suggested about 30 s, and nothing showed which
// attempts had failed or why. This history makes that visible.

/// One background reconnect attempt made by an ``IcomLANTransport`` with
/// ``IcomLANConfiguration/autoReconnect`` on.
public struct IcomLANReconnectAttempt: Sendable, Equatable {
    /// When the attempt started.
    public let started: Date
    /// How long the handshake ran before it succeeded or failed.
    public let duration: Duration
    /// Why the attempt failed, or `nil` if it re-established the session.
    public let failure: String?
}

extension IcomLANTransport {
    /// The most recent background reconnect attempts, oldest first (at most
    /// ``IcomLANSession/reconnectAttemptLimit``), including the one that
    /// succeeded. Empty until a session has been lost with
    /// ``IcomLANConfiguration/autoReconnect`` on.
    ///
    /// ```swift
    /// for attempt in await transport.reconnectAttempts {
    ///     print(attempt.started, attempt.failure ?? "reconnected")
    /// }
    /// ```
    public var reconnectAttempts: [IcomLANReconnectAttempt] {
        get async { await session.reconnectAttempts }
    }
}

extension IcomLANSession {
    /// How many reconnect attempts ``reconnectAttempts`` keeps.
    static let reconnectAttemptLimit = 100

    /// Appends one attempt to the history, dropping the oldest past the limit.
    func recordReconnectAttempt(started: Date, duration: Duration, failure: String?) {
        reconnectAttempts.append(IcomLANReconnectAttempt(started: started, duration: duration, failure: failure))
        if reconnectAttempts.count > Self.reconnectAttemptLimit {
            reconnectAttempts.removeFirst(reconnectAttempts.count - Self.reconnectAttemptLimit)
        }
    }
}
