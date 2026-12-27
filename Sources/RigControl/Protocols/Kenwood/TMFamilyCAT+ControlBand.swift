import Foundation

// MARK: - Control band at connect and on `get_vfo`
//
// Hamlib ba5c3640c, TM-D710(G) (model 2034) and TM-V71(A) (model 2035):
//
//   get_vfo   `tmd710_get_vfo` (tmd710.c:1906-1937): `BC` must answer
//             `BC c,p` (`tmd710_get_vfo_num`, tmd710.c:678-729, sscanf of two
//             numbers), then `VM c` must answer `VM c,m`
//             (`tmd710_get_vfo_and_mode`, tmd710.c:731-772). Band c is VFO A
//             or B; m 0 is VFO mode, 1 memory and 2 call report RIG_VFO_MEM,
//             anything else (3 is WX) is RIG_EVFO.
//   open      TM-D710(G): `tmd710_open` (tmd710.c:657-676) runs that get_vfo
//             and `tmd710_get_split_vfo` (one more `BC`), ignoring both
//             results; TM-V71(A): `kenwood_open` (tmd710.c:520). rig_open then
//             calls rig_get_vfo (rig.c:2182), which sends `BC`, `VM c` (unless
//             its VFO cache is still fresh) and makes the answer the current
//             VFO.
//
// We send that last exchange once at connect: `BC`, `VM c`, preceded on the
// TM-V71(A) by kenwood_open's `ID` (KenwoodHandheldIdentity.swift). Divergence: the
// TM-D710(G)'s own open-time reads (`BC`, `VM c`, `BC`) repeat the same reads
// and only seed Hamlib's split routing, which this backend does not model.
// The PTT band (`p`) is not used.
//
// Divergence: where Hamlib reports RIG_VFO_MEM for a band in memory or call
// mode, we report the band. ``VFO`` has no memory case, and the band is what
// Hamlib's MEM resolves to on every per-band command (`tmd710_resolve_vfo`,
// tmd710.c:774-814, reads `BC` again).

extension TMFamilyCAT: ReadsVFOAtConnect {

    /// Reads the control band with `BC` and its mode with `VM`, as Hamlib's
    /// `tmd710_get_vfo`.
    ///
    /// - Returns: `.a` for band A, `.b` for band B.
    /// - Throws: ``RigError/invalidResponse`` for a malformed reply or a band
    ///   in WX mode, or a transport error.
    func selectedVFO() async throws -> VFO {
        try await withCATTransaction { try await readVFOInTransaction() }
    }

    /// `tmd710_get_vfo`: `BC` → `BC c,p`, then `VM c` → `VM c,m`.
    func readVFOInTransaction() async throws -> VFO {
        let band = try await controlBandInTransaction()
        let digit = band == .b ? "1" : "0"
        try await sendCommand("VM \(digit)")
        try Self.checkVFOMode(try await receiveResponse())
        return band
    }

    /// A `VM c,m` reply (6 characters, as `kenwood_safe_transaction` checks)
    /// with m 0 (VFO), 1 (memory) or 2 (call).
    static func checkVFOMode(_ reply: String) throws {
        let characters = Array(reply)
        guard characters.count == 6, reply.hasPrefix("VM "), characters[4] == ",",
              ["0", "1", "2"].contains(characters[5]) else {
            throw RigError.invalidResponse
        }
    }

    /// Establishes the control band once the port is open (see the file
    /// comment). ``RigController/connect()`` calls it.
    ///
    /// - Returns: The control band, or nil (band A assumed) when the radio
    ///   does not answer or answers out of format.
    func establishVFOAtConnect() async -> VFO? {
        try? await withCATTransaction {
            if probesIdentityAtConnect {
                // TM-V71(A): kenwood_open's `ID` first (KenwoodHandheldIdentity.swift).
                identityAtConnect = await KenwoodIdentityProbe.probe(
                    send: { try await sendCommand($0) }, receive: { try await receiveResponse() })
                if identityAtConnect == .noAnswer { return nil }
                // On a TM-V71 reply, kenwood_open's `AI` read and `AI0`
                // (KenwoodAutoInformation.swift).
                if identityAtConnect == .identified("TM-V71") {
                    autoInformationToRestore = await KenwoodAutoInformation.openHandheld(
                        .hfForm, restores: true,
                        send: { try await sendCommand($0) }, receive: { try await receiveResponse() })
                }
            }
            return try await readVFOInTransaction()
        }
    }
}
