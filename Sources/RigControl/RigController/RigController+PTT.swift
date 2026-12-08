import Foundation

// MARK: - PTT Control

extension RigController {

    /// Sets the Push-To-Talk (PTT) state.
    ///
    /// When PTT is enabled, the radio will transmit. When disabled, it will receive.
    ///
    /// - Parameter enabled: True to transmit, false to receive
    /// - Throws: `RigError` if operation fails
    ///
    /// - Important: Always disable PTT when finished transmitting to avoid
    ///   accidentally transmitting when not intended.
    ///
    /// Unkeying (`false`) is safe from a cancelled task, such as an abort
    /// path or a SwiftUI `.task` going away: the command is still sent and
    /// its reply awaited, and it goes ahead of CAT commands already queued
    /// (it waits only for the one in progress). Keying (`true`) honours
    /// cancellation and queues in order. Calls made directly on a protocol
    /// through ``rawProtocol`` queue in order and honour cancellation.
    ///
    /// The state commanded here is cached (as Hamlib caches `routing.ptt`) and
    /// steers split frequency writes on the K3 family. Keying from the front
    /// panel, VOX or a hardware PTT line updates the cache only when PTT
    /// polling is on (``RigController/PollingConfiguration/ptt``); ``isPTTEnabled()`` reads the
    /// radio but does not update it.
    ///
    /// If keying throws, the radio may still have keyed (the error can
    /// arrive after the command was sent), so the cached state is set to
    /// keyed and the error rethrown. Call `setPTT(false)` after a failed key.
    /// The library has no transmit time-out timer, as Hamlib has none; an
    /// application that needs one must run its own.
    ///
    /// - Example:
    /// ```swift
    /// try await rig.setPTT(true)   // Start transmitting
    /// // ... transmit audio ...
    /// try await rig.setPTT(false)  // Stop transmitting
    /// ```
    public func setPTT(_ enabled: Bool) async throws {
        guard connected else {
            throw RigError.notConnected
        }
        if enabled {
            do {
                try await proto.setPTT(true)
            } catch {
                // The key bytes may have reached the radio before the error
                // (a cancellation or timeout while awaiting the reply), so
                // the state is unknown; record it as keyed so the keyed-state
                // guards (rigctld h/H, FT-817 `I`, K3 split) stay closed
                // until an unkey or PTT polling says otherwise. Review S1.
                await stateCache.store(true, forKey: "ptt")
                throw error
            }
        } else {
            // An unstructured task does not inherit the caller's
            // cancellation, so the write and its verification complete;
            // `unkeying` (a task-local, copied into the task) puts it at the
            // head of the CAT queue.
            let radio = proto
            try await CATTransactionGate.$unkeying.withValue(true) {
                try await Task { try await radio.setPTT(false) }.value
            }
        }
        // Last commanded PTT state, like Hamlib's cached routing.ptt; split
        // routing uses it, and polling then won't re-emit this change.
        await stateCache.store(enabled, forKey: "ptt")
        emit(.pttChanged(enabled: enabled))
    }

    /// The last PTT state commanded through ``setPTT(_:)``, seen by PTT
    /// polling or reported by an Icom transceive frame; `false` if none.
    /// `true` after a key that threw, since the radio may have keyed.
    var lastKnownPTT: Bool {
        get async { await stateCache.getIfValid("ptt", maxAge: .greatestFiniteMagnitude) ?? false }
    }

    /// Gets the current PTT state.
    ///
    /// - Returns: True if transmitting, false if receiving
    /// - Throws: `RigError` if operation fails
    public func isPTTEnabled() async throws -> Bool {
        guard connected else {
            throw RigError.notConnected
        }
        return try await proto.getPTT()
    }
}
