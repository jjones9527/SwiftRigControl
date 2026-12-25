import Foundation

// MARK: - VFO selection for frequency and mode (FT-100 / FT-100D)
//
// Why: set frequency (`0A`), set mode (`0C`) and the status block (`10`) act
// on the selected VFO. Through v1.6.0 the `vfo` argument was ignored, so
// `setFrequency(_, vfo: .b)` silently wrote VFO A when A was selected.
//
// Hamlib (upstream `ba5c3640c`) declares the FT-100 non-targetable
// (`targetable_vfo = RIG_TARGETABLE_NONE`, ft100.c:353), so `src/rig.c`
// selects the VFO, operates and selects the previous one again, also when
// the operation failed, reporting the operation's error first: `rig_set_freq`
// rig.c:2977-3017 and 3096-3100, `rig_get_freq` 3332-3381, `rig_set_mode`
// 3640-3708, `rig_get_mode` 3866-3900. `ft100_set_vfo` sends the direct
// selects `00 00 00 00 05` (A) / `00 00 00 01 05` (B) with no reply
// (ft100.c:841-874); `ft100_get_vfo` reads the flags block (`00 00 00 01 FA`,
// 8 bytes) and reports VFO B when byte 1 bit 2 is set (ft100.c:884-910).
//
// Divergence: Hamlib compares against its current VFO cached at rig_open
// (rig.c:2182) and sends nothing for that VFO; we have no cache, so a library
// call reads the flags block first (the operator may have changed VFO on the
// front panel). A rigctld request with no VFO token is RIG_VFO_CURR and reads
// nothing (task-local `IcomCIVProtocol.requestTargetsCurrentVFO`).

extension YaesuFT100CAT {

    /// Runs `body` with `vfo` selected, then selects the previous VFO again,
    /// also when `body` throws (`body`'s error wins). Call inside a CAT
    /// transaction.
    ///
    /// - Parameters:
    ///   - vfo: The VFO `body` acts on; `.main` is VFO A and `.sub` VFO B.
    ///   - body: The operation on the selected VFO.
    /// - Returns: `body`'s result.
    func withVFOSelected<T: Sendable>(_ vfo: VFO, _ body: () async throws -> T) async throws -> T {
        if IcomCIVProtocol.requestTargetsCurrentVFO {
            // rigctld request with no VFO token: Hamlib RIG_VFO_CURR.
            return try await body()
        }
        let target: VFO = (vfo == .b || vfo == .sub) ? .b : .a
        let previous = try await readSelectedVFOInTransaction()
        guard previous != target else { return try await body() }
        try await selectVFOInTransaction(target)
        let result: T
        do {
            result = try await body()
        } catch {
            try? await selectVFOInTransaction(previous)
            throw error
        }
        try await selectVFOInTransaction(previous)
        return result
    }

    /// Hamlib `ft100_get_vfo`: flags byte 1 bit 2 set means VFO B.
    func readSelectedVFOInTransaction() async throws -> VFO {
        let flags = try await readBlock(opcodeFrame: [0x00, 0x00, 0x00, 0x01, 0xFA],
                                        length: Self.flagsLength)
        return flags[flags.startIndex + 1] & 0x04 != 0 ? .b : .a
    }
}

extension YaesuFT100CAT: ReadsSelectedVFO {
    /// Reads the selected VFO from the flags block, as Hamlib `ft100_get_vfo`.
    /// - Returns: `.a` or `.b`.
    /// - Throws: A transport error or `RigError.timeout`.
    func selectedVFO() async throws -> VFO {
        try await withCATTransaction { try await readSelectedVFOInTransaction() }
    }
}
