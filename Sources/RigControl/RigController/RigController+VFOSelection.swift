import Foundation

// MARK: - VFO Control

extension RigController {

    /// Selects which VFO is active.
    ///
    /// - Parameter vfo: The VFO to select
    /// - Throws: `RigError` if operation fails
    public func selectVFO(_ vfo: VFO) async throws {
        guard connected else {
            throw RigError.notConnected
        }
        try await proto.selectVFO(vfo)
        // `.a` / `.b` and untargeted reads now address another VFO or receiver.
        await invalidateVFOStateCache()
        await stateCache.store(vfo, forKey: "selected_vfo")
        emit(.vfoSelected(vfo))
    }

    /// Returns the selected VFO or receiver.
    ///
    /// Radios that report their selection (Kenwood `IF`/`CB`, Yaesu `VS`)
    /// are queried. Others return the VFO last selected through
    /// ``selectVFO(_:)``, defaulting to VFO A, as Hamlib's `rig_get_vfo`
    /// does for backends without `get_vfo`.
    ///
    /// ```swift
    /// try await rig.selectVFO(.b)
    /// let vfo = try await rig.currentVFO()   // .b
    /// ```
    /// - Returns: The selected VFO.
    /// - Throws: `RigError.notConnected`, or a protocol error from the query.
    public func currentVFO() async throws -> VFO {
        guard connected else { throw RigError.notConnected }
        if let reader = proto as? any ReadsSelectedVFO {
            do {
                let vfo = try await reader.selectedVFO()
                await stateCache.store(vfo, forKey: "selected_vfo")
                return vfo
            } catch RigError.unsupportedOperation {
                // e.g. a Yaesu without VS: fall back to the last selection.
            }
        }
        let cached: VFO? = await stateCache.getIfValid("selected_vfo", maxAge: .greatestFiniteMagnitude)
        return cached ?? .a
    }

    /// The last selected or read VFO, without radio I/O (defaults to A).
    func lastSelectedVFO() async -> VFO {
        let cached: VFO? = await stateCache.getIfValid("selected_vfo", maxAge: .greatestFiniteMagnitude)
        return cached ?? .a
    }
}
