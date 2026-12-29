import Foundation

// MARK: - Mode Control

extension RigController {

    /// Sets the operating mode of the specified VFO.
    ///
    /// - Parameters:
    ///   - mode: The desired operating mode
    ///   - vfo: The VFO to set (defaults to VFO A)
    ///
    /// - Throws: `RigError` if operation fails
    ///
    /// - Example:
    /// ```swift
    /// try await rig.setMode(.usb, vfo: .a)  // USB for SSTV on 20m
    /// ```
    public func setMode(_ mode: Mode, vfo: VFO = .a) async throws {
        guard connected else {
            throw RigError.notConnected
        }
        try await proto.setMode(mode, vfo: vfo)
        // Every name, not just `vfo`: they overlap (RigController+CacheInvalidation).
        await invalidateModeCache()
        await notePublishedMode(mode, vfo: vfo)
        emit(.modeChanged(vfo: vfo, mode: mode))
    }

    /// Sets the operating mode with a passband, as Hamlib's `rig_set_mode`
    /// (rigctl `M <mode> <passband>`).
    ///
    /// On the IC-9100 and IC-910H the passband picks the `06` filter byte
    /// and sets the DSP filter width (`1A 03`) as Hamlib does; see
    /// ``IcomCIVProtocol/setMode(_:passband:vfo:)``. So does the IC-9700 in
    /// satellite mode for VFO B / Sub. On every other radio the passband is
    /// not used and this is ``setMode(_:vfo:)``.
    ///
    /// - Parameters:
    ///   - mode: The desired operating mode.
    ///   - passband: The passband in hertz; 0 for the radio's normal
    ///     passband, -1 to keep the current filter (Hamlib
    ///     `RIG_PASSBAND_NORMAL` / `RIG_PASSBAND_NOCHANGE`).
    ///   - vfo: The VFO to set (defaults to VFO A).
    /// - Throws: `RigError` if the operation fails.
    ///
    /// - Example:
    /// ```swift
    /// try await rig.setMode(.usb, passband: 2400, vfo: .a)
    /// ```
    public func setMode(_ mode: Mode, passband: Int, vfo: VFO = .a) async throws {
        guard connected else {
            throw RigError.notConnected
        }
        if let icom = proto as? IcomCIVProtocol {
            try await icom.setMode(mode, passband: passband, vfo: vfo)
        } else {
            try await proto.setMode(mode, vfo: vfo)
        }
        await invalidateModeCache()
        await notePublishedMode(mode, vfo: vfo)
        emit(.modeChanged(vfo: vfo, mode: mode))
    }

    /// Gets the current operating mode of the specified VFO.
    ///
    /// - Parameters:
    ///   - vfo: The VFO to query (defaults to VFO A)
    ///   - cached: Whether to use cached value if available (defaults to true)
    /// - Returns: The current operating mode
    /// - Throws: `RigError` if operation fails
    ///
    /// # Caching
    /// When `cached` is true, returns cached mode if available and recent.
    /// Set `cached` to false to force a fresh query.
    public func mode(vfo: VFO = .a, cached: Bool = true) async throws -> Mode {
        guard connected else {
            throw RigError.notConnected
        }

        if cached,
           let value: Mode = await stateCache.getIfValid("mode_\(vfo)", maxAge: 0.5) {
            return value
        }
        if !cached {
            await stateCache.invalidate("mode_\(vfo)")
        }
        let value = try await proto.getMode(vfo: vfo)
        await stateCache.store(value, forKey: "mode_\(vfo)")
        return value
    }
}
