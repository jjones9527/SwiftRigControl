import Foundation

// MARK: - Control band at connect and on `get_vfo`
//
// Hamlib ba5c3640c, TH-F6A (model 2019) and TH-F7E (model 2020):
//
//   open      `thf6a_open` / `thf7e_open` are `kenwood_open` (thf6a.c:284-287,
//             thf7.c:278-281); rig_open then calls rig_get_vfo (rig.c:2182)
//             and makes the answer the current VFO.
//   get_vfo   `thf6a_get_vfo` / `thf7e_get_vfo` (thf6a.c:293-326,
//             thf7.c:287-320) through `th_get_vfo_char` (th.c:500-584):
//             `BC` answers `BC c` or `BC c,x` (lengths 4 and 6 only), c 0 is
//             band A and 1 band B; then `VMC c` answers `VMC c,m` (7
//             characters). m 0 (VFO) and 3 (fine step) report the band, 1 (MR),
//             2 (CALL) and 4 (INFO) RIG_VFO_MEM, anything else RIG_EVFO.
//
// We send kenwood_open's `ID` and then that get_vfo exchange at connect
// (`ID`, `BC`, `VMC c`), and the exchange alone for `get_vfo`.
//
// Divergence: where Hamlib reports RIG_VFO_MEM for a band in MR, CALL or INFO
// mode, we report the band, as for the TM family (``VFO`` has no memory case).

extension THFamilyCAT: ReadsSelectedVFO, ReadsVFOAtConnect {

    /// Reads the control band with `BC` and its mode with `VMC`, as Hamlib's
    /// `thf6a_get_vfo` / `thf7e_get_vfo`.
    ///
    /// - Returns: `.a` for band A, `.b` for band B.
    /// - Throws: ``RigError/invalidResponse`` for a malformed reply or an
    ///   unknown band mode, or a transport error.
    func selectedVFO() async throws -> VFO {
        try await withCATTransaction { try await readVFOInTransaction() }
    }

    /// `th_get_vfo_char`: `BC` → `BC c` / `BC c,x`, then `VMC c` → `VMC c,m`.
    func readVFOInTransaction() async throws -> VFO {
        try await sendCommand("BC")
        let (band, digit) = try Self.controlBand(from: try await receiveResponse())
        try await sendCommand("VMC \(digit)")
        try Self.checkBandMode(try await receiveResponse())
        return band
    }

    /// The band in a `BC c` (length 4) or `BC c,x` (length 6) reply.
    static func controlBand(from reply: String) throws -> (VFO, Character) {
        let characters = Array(reply)
        guard reply.hasPrefix("BC "),
              characters.count == 4 || (characters.count == 6 && characters[4] == ",") else {
            throw RigError.invalidResponse
        }
        switch characters[3] {
        case "0": return (.a, "0")
        case "1": return (.b, "1")
        default: throw RigError.invalidResponse
        }
    }

    /// A `VMC c,m` reply (7 characters) with m 0-4.
    static func checkBandMode(_ reply: String) throws {
        let characters = Array(reply)
        guard characters.count == 7, reply.hasPrefix("VMC "), characters[5] == ",",
              ["0", "1", "2", "3", "4"].contains(characters[6]) else {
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
            // kenwood_open's `ID` first (KenwoodHandheldIdentity.swift).
            identityAtConnect = await KenwoodIdentityProbe.probe(
                send: { try await sendCommand($0) }, receive: { try await receiveResponse() })
            if identityAtConnect == .noAnswer { return nil }
            // On this model's reply, kenwood_open's `AI` read and `AI0`
            // (KenwoodAutoInformation.swift).
            if case .identified(let model) = identityAtConnect, identityModels.contains(model) {
                autoInformationToRestore = await KenwoodAutoInformation.openHandheld(
                    .hfForm, restores: true,
                    send: { try await sendCommand($0) }, receive: { try await receiveResponse() })
            }
            return try await readVFOInTransaction()
        }
    }
}
