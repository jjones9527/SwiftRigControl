import Foundation

// MARK: - Frequency Control

extension RigController {

    /// Sets the operating frequency of the specified VFO.
    ///
    /// - Parameters:
    ///   - hz: The desired frequency in Hertz (e.g., 14230000 for 14.230 MHz)
    ///   - vfo: The VFO to set (defaults to VFO A)
    ///
    /// - Throws:
    ///   - `RigError.notConnected` if not connected
    ///   - `RigError.commandFailed` if radio rejects the frequency
    ///   - `RigError.timeout` if radio doesn't respond
    ///
    /// - Example:
    /// ```swift
    /// try await rig.setFrequency(14_230_000, vfo: .a)  // 20m SSTV calling frequency
    /// ```
    public func setFrequency(_ hz: UInt64, vfo: VFO = .a) async throws {
        guard connected else {
            throw RigError.notConnected
        }
        try await proto.setFrequency(hz, vfo: vfo)
        // Every name, not just `vfo`: they overlap (RigController+CacheInvalidation).
        await invalidateFrequencyCache()
        await notePublishedFrequency(hz, vfo: vfo)
        emit(.frequencyChanged(vfo: vfo, hz: hz))
    }

    /// Applies a rigctld split-frequency request (`I`) the way Hamlib's
    /// `rig_set_split_freq` does (`rig.c`, Hamlib 49d0aeb).
    ///
    /// - K3 / K3S, not transmitting: the combined verified transaction
    ///   (VFO B first, then split), as `rig_has_fixed_k3_split` selects
    ///   regardless of the current split state.
    /// - K4 and a transmitting K3: verified split on, then VFO B.
    /// - FT-817/818/857/897 family: split on, toggle, write, toggle back.
    ///   While keyed, OK without I/O if VFO B was set to `hz` within 1 s
    ///   (Hamlib's early return); otherwise refused.
    /// - Icom: turn split on if it is off, then `0x25`, XCHG / `05` / XCHG
    ///   or select-write-restore, as `icom_set_split_freq`
    ///   (`IcomCIVProtocol+SplitFrequency.swift`).
    /// - Other radios: turn split on if it is off, then write the transmit
    ///   VFO. A radio that cannot report split state is enabled
    ///   unconditionally, as Hamlib does when its cached routing is unknown.
    internal func setRigctldSplitFrequency(_ hz: UInt64) async throws {
        if let elecraft = proto as? ElecraftProtocol, [.k3, .k3S, .k4].contains(elecraft.model) {
            let transmitting: Bool = await stateCache.getIfValid("ptt", maxAge: .greatestFiniteMagnitude) ?? false
            if elecraft.model != .k4, !transmitting {
                try await elecraft.setSplitFrequencyMode(hz, mode: nil)
            } else {
                try await elecraft.setSplit(true)
                try await elecraft.setFrequency(hz, vfo: .b)
            }
            await invalidateFrequencyCache()
            await notePublishedFrequency(hz, vfo: .b)
            emit(.frequencyChanged(vfo: .b, hz: hz))
            return
        }
        if let portable = proto as? YaesuPortableCAT {
            // While keyed, rig.c:4933-4943 (8fbfedd) answers OK without I/O
            // when the TX VFO already holds the frequency. These radios
            // cannot read VFO B, so Hamlib's rig_get_freq only succeeds from
            // its frequency cache (1 s, cache.c:120), filled by the previous
            // `I` (rig.c:5034); `freq_B` plays that part here. Otherwise
            // Hamlib toggles VFOs while transmitting. We refuse instead
            // (review N1, 2026-12-07): the toggle would move the transmitter
            // to VFO B and back mid-transmission. The split write Hamlib sends
            // first when its cached split state is off is skipped too.
            if await lastKnownPTT {
                if let current: UInt64 = await stateCache.getIfValid("freq_\(VFO.b)", maxAge: 1.0), current == hz {
                    return
                }
                throw RigError.commandFailed("Cannot set the split TX frequency while transmitting")
            }
            try await portable.setSplitFrequencyByToggling(hz)
            // rig_set_cache_freq(rig, tx_vfo, tx_freq), rig.c:5034.
            await invalidateFrequencyCache()
            await stateCache.store(hz, forKey: "freq_\(VFO.b)")
            await notePublishedFrequency(hz, vfo: .b)
            emit(.splitChanged(enabled: true))
            emit(.frequencyChanged(vfo: .b, hz: hz))
            return
        }
        let enabled: Bool
        do {
            enabled = try await isSplitEnabled()
        } catch RigError.unsupportedOperation {
            enabled = false
        }
        if !enabled { try await setSplit(true) }
        if let icom = proto as? IcomCIVProtocol {
            // 0x25, XCHG / 05 / XCHG, or select-write-restore, as
            // icom_set_split_freq (IcomCIVProtocol+SplitFrequency).
            let transmit = try await icom.setSplitTransmitFrequency(hz)
            await invalidateFrequencyCache()
            await notePublishedFrequency(hz, vfo: transmit)
            emit(.frequencyChanged(vfo: transmit, hz: hz))
            return
        }
        try await setFrequency(hz, vfo: try await rigctldTransmitVFO())
    }

    /// Resolves the split transmit VFO from the backend's routing state.
    ///
    /// Icom has no TX-VFO readback: the transmit VFO is the one opposite the
    /// current selection while split is on (Hamlib `icom_get_split_vfos`).
    /// Backends without routing readback keep SwiftRigControl's B/Sub
    /// transmit convention.
    internal func rigctldTransmitVFO() async throws -> VFO {
        if let radio = proto as? KenwoodProtocol { return try await radio.getSplitRouting().txVFO }
        if let radio = proto as? YaesuCATProtocol { return try await radio.getSplitRouting().txVFO }
        if let radio = proto as? ElecraftProtocol { return try await radio.getSplitRouting().txVFO }
        if proto is IcomCIVProtocol {
            let selected = try await currentVFO()
            let split: Bool
            do {
                split = try await isSplitEnabled()
            } catch RigError.unsupportedOperation {
                split = true
            }
            guard split else { return selected }
            switch selected {
            case .main: return .sub
            case .sub: return .main
            case .b: return .a
            default: return .b
            }
        }
        return .b
    }

    /// Gets the current operating frequency of the specified VFO.
    ///
    /// - Parameters:
    ///   - vfo: The VFO to query (defaults to VFO A)
    ///   - cached: Whether to use cached value if available (defaults to true)
    /// - Returns: The current frequency in Hertz
    /// - Throws: `RigError` if operation fails
    ///
    /// # Caching
    /// When `cached` is true, the controller returns a cached frequency if available
    /// and less than 500ms old. This significantly improves performance for frequent
    /// queries (10-20x faster). Set `cached` to false to force a fresh query.
    ///
    /// - Example:
    /// ```swift
    /// // Fast cached read
    /// let freq = try await rig.frequency(cached: true)
    ///
    /// // Force fresh query
    /// let freshFreq = try await rig.frequency(cached: false)
    /// ```
    public func frequency(vfo: VFO = .a, cached: Bool = true) async throws -> UInt64 {
        guard connected else {
            throw RigError.notConnected
        }

        if cached,
           let value: UInt64 = await stateCache.getIfValid("freq_\(vfo)", maxAge: 0.5) {
            return value
        }
        if !cached {
            await stateCache.invalidate("freq_\(vfo)")
        }
        let value = try await proto.getFrequency(vfo: vfo)
        await stateCache.store(value, forKey: "freq_\(vfo)")
        return value
    }
}
