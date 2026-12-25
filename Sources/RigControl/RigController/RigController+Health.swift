import Foundation

// MARK: - Connection health monitor (Phase 2.3)

extension RigController {

    /// Configuration for the connection-health monitor.
    ///
    /// The monitor periodically probes the radio (a cheap
    /// `getFrequency` read) and tracks consecutive failures. After
    /// ``degradeAfter`` consecutive failures the connection is
    /// marked `.degraded(reason:)`. A subsequent successful probe
    /// transitions back to `.connected`.
    ///
    /// If ``retryPolicy`` is non-nil, the monitor also drives
    /// automatic reconnection — on persistent failure it tears down
    /// the protocol's transport and calls `connect()` again with
    /// the configured backoff. State transitions through
    /// `.reconnecting(attempt:)` and either lands on `.connected`
    /// (on success) or `.disconnected` (after `maxAttempts`).
    ///
    /// Defaults are tuned for "long-running rig session" use cases:
    /// a 5-second heartbeat is plenty for catching a yanked USB
    /// cable without flooding the radio with traffic, and three
    /// failures filter out one-off timeouts that real radios
    /// sometimes emit under load.
    public struct HealthMonitorConfiguration: Sendable {
        /// Seconds between heartbeat probes. Default 5 s. Lower
        /// values surface failures sooner at the cost of more
        /// traffic; higher values are kinder to slow CI-V buses.
        public var heartbeatInterval: TimeInterval

        /// Consecutive probe failures required before the
        /// connection transitions to `.degraded`. Filters out
        /// occasional one-off timeouts that real radios emit
        /// under load.
        public var degradeAfter: Int

        /// If non-nil, the monitor automatically attempts to
        /// reconnect from `.degraded` using this policy. If `nil`,
        /// the connection stays in `.degraded` until either a
        /// successful probe recovers it or the caller intervenes.
        public var retryPolicy: RetryPolicy?

        /// Creates a configuration. Defaults: 5 s heartbeat, 3
        /// failures to degrade, no auto-reconnect.
        public init(
            heartbeatInterval: TimeInterval = 5.0,
            degradeAfter: Int = 3,
            retryPolicy: RetryPolicy? = nil
        ) {
            self.heartbeatInterval = heartbeatInterval
            self.degradeAfter = degradeAfter
            self.retryPolicy = retryPolicy
        }
    }

    /// Exponential-backoff retry policy for the connection-health
    /// monitor's auto-reconnect path.
    ///
    /// Delay between attempt N and attempt N+1 is
    /// `min(initialDelay * multiplier^N, maxDelay)`. With the
    /// defaults — 1 s initial, 30 s cap, 2× growth — the sequence
    /// is 1, 2, 4, 8, 16, 30, 30, … seconds.
    public struct RetryPolicy: Sendable {
        /// Maximum reconnect attempts before giving up. `nil` means
        /// retry forever.
        public var maxAttempts: Int?

        /// Delay before the first reconnect attempt.
        public var initialDelay: TimeInterval

        /// Upper bound on inter-attempt delay.
        public var maxDelay: TimeInterval

        /// Backoff multiplier (≥ 1.0).
        public var multiplier: Double

        /// Creates a retry policy. Defaults retry forever with
        /// 1 s/2 s/4 s/8 s/16 s/30 s/30 s/… backoff.
        public init(
            maxAttempts: Int? = nil,
            initialDelay: TimeInterval = 1.0,
            maxDelay: TimeInterval = 30.0,
            multiplier: Double = 2.0
        ) {
            self.maxAttempts = maxAttempts
            self.initialDelay = initialDelay
            self.maxDelay = maxDelay
            self.multiplier = multiplier
        }

        /// Delay before the N-th attempt (1-based).
        internal func delay(forAttempt attempt: Int) -> TimeInterval {
            let exponent = max(0, attempt - 1)
            let raw = initialDelay * pow(multiplier, Double(exponent))
            return min(raw, maxDelay)
        }
    }

    /// Starts (or restarts) the connection-health monitor.
    ///
    /// Calling this while the monitor is already running stops the
    /// previous instance first. The monitor stops automatically on
    /// `disconnect()` — there's nothing to probe on a closed
    /// transport.
    ///
    /// ## Example
    ///
    /// ```swift
    /// // Heartbeat only — no auto-reconnect.
    /// await rig.startHealthMonitor()
    ///
    /// // Heartbeat with auto-reconnect forever.
    /// await rig.startHealthMonitor(.init(
    ///     heartbeatInterval: 5,
    ///     degradeAfter: 3,
    ///     retryPolicy: RigController.RetryPolicy()
    /// ))
    /// ```
    public func startHealthMonitor(_ config: HealthMonitorConfiguration = .init()) {
        stopHealthMonitorInternal()
        healthMonitorTask = Self.makeHealthMonitorTask(for: self, config: config)
    }

    /// Stops the connection-health monitor. Idempotent.
    public func stopHealthMonitor() {
        stopHealthMonitorInternal()
    }

    /// True when the health monitor is currently active.
    public var isMonitoringHealth: Bool {
        healthMonitorTask != nil
    }

    // MARK: - Internal plumbing

    internal func stopHealthMonitorInternal() {
        healthMonitorTask?.cancel()
        healthMonitorTask = nil
    }

    /// What the monitor does after its next sleep.
    internal enum HealthMonitorStep: Sendable, Equatable {
        case heartbeat(consecutiveFailures: Int)
        case reconnect(attempt: Int)
        case stop
    }

    /// The monitor's loop. It holds the controller only weakly, and
    /// never across a sleep, so a controller dropped without
    /// `disconnect()` is still deallocated (its `deinit` cancels this
    /// task). Each step runs on the actor.
    private nonisolated static func makeHealthMonitorTask(
        for controller: RigController,
        config: HealthMonitorConfiguration
    ) -> Task<Void, Never> {
        Task { [weak controller] in
            let heartbeatNanos = UInt64(config.heartbeatInterval * 1_000_000_000)
            var step = HealthMonitorStep.heartbeat(consecutiveFailures: 0)
            while !Task.isCancelled {
                switch step {
                case .stop:
                    return

                case .heartbeat(let failures):
                    do {
                        try await Task.sleep(nanoseconds: heartbeatNanos)
                    } catch {
                        return  // Cancelled.
                    }
                    guard let controller else { return }
                    step = await controller.healthHeartbeat(config: config, consecutiveFailures: failures)

                case .reconnect(let attempt):
                    guard let policy = config.retryPolicy,
                          await controller?.beginReconnectAttempt(attempt, policy: policy) == true else {
                        return
                    }
                    let delay = policy.delay(forAttempt: attempt)
                    do {
                        try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    } catch {
                        return  // Cancelled.
                    }
                    guard let controller else { return }
                    step = await controller.finishReconnectAttempt(attempt)
                }
            }
        }
    }

    /// One heartbeat probe. Returns the monitor's next step.
    private func healthHeartbeat(
        config: HealthMonitorConfiguration,
        consecutiveFailures: Int
    ) async -> HealthMonitorStep {
        // If we're already disconnected (e.g. the user called
        // disconnect()), exit cleanly — no point heartbeating a
        // closed transport.
        guard connected else { return .stop }

        do {
            // Probe the VFO the radio is already on, as a rigctld request
            // with no VFO token does (Hamlib RIG_VFO_CURR). An explicit
            // `.a` made every heartbeat select A and back on an Icom
            // sitting on VFO B / Sub, and toggle an FT-817 family radio.
            let vfo = await lastSelectedVFO()
            _ = try await IcomCIVProtocol.$requestTargetsCurrentVFO.withValue(true) {
                try await proto.getFrequency(vfo: vfo)
            }
            if consecutiveFailures > 0 {
                // Recovered from degraded state.
                transition(to: .connected)
            }
            return .heartbeat(consecutiveFailures: 0)
        } catch {
            let failures = consecutiveFailures + 1
            if failures >= config.degradeAfter,
               case .connected = connectionState {
                transition(to: .degraded(reason: "heartbeat: \(error)"))
            }

            // Auto-reconnect path. Tear down and re-establish.
            if config.retryPolicy != nil, case .degraded = connectionState {
                return .reconnect(attempt: 1)
            }
            return .heartbeat(consecutiveFailures: failures)
        }
    }

    /// Starts reconnect attempt `attempt` (1-based), or gives up when
    /// the policy's `maxAttempts` is exhausted. Returns `false` when
    /// the monitor should stop. Every transition emits the
    /// corresponding event.
    private func beginReconnectAttempt(_ attempt: Int, policy: RetryPolicy) async -> Bool {
        if let max = policy.maxAttempts, attempt > max {
            // Give up. Close out and report disconnected.
            await proto.disconnect()
            connected = false
            transition(to: .disconnected)
            return false
        }
        transition(to: .reconnecting(attempt: attempt))
        return true
    }

    /// Runs reconnect attempt `attempt` once its backoff delay has
    /// passed. Returns the monitor's next step.
    private func finishReconnectAttempt(_ attempt: Int) async -> HealthMonitorStep {
        // Tear down the previous transport state first — some
        // failures leave the port half-open. Ignore errors here;
        // we're about to try a fresh connect anyway.
        await proto.disconnect()

        do {
            try await proto.connect()
            transition(to: .connected)
            return .heartbeat(consecutiveFailures: 0)  // Back to the heartbeat loop.
        } catch {
            return .reconnect(attempt: attempt + 1)
        }
    }
}
