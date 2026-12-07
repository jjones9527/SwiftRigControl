import Foundation

// MARK: - RIT / XIT (Hamlib tt565_set_rit … tt565_get_xit)
//
// Hamlib 8fbfedd orion.c:955-1060, Orion and Orion II (tt565_caps,
// max_rit/max_xit 8 kHz): RIT is `*RMR<Hz>` on the main receiver, read with
// `?RMR` → `@RMR<Hz>`; XIT is `*RMX<Hz>` / `?RMX`, main only. A non-zero
// offset turns the clarifier on and 0 turns it off; there is no separate
// switch. The writes have no reply. which_receiver resolves the current VFO
// to the main receiver here, since the Orion has no VFO select and Hamlib's
// cached selection starts on A. The Eagle (tt599_caps) has no RIT or XIT.

extension TenTecOrionProtocol: SupportsRIT, SupportsXIT {

    /// Sets the main-receiver RIT offset (`*RMR`); disabled writes 0.
    ///
    /// - Parameter state: Offset in Hz, ±8000.
    /// - Throws: `RigError.unsupportedOperation` on the Eagle,
    ///   `RigError.invalidParameter` for an offset out of range, or a
    ///   transport error.
    ///
    /// - Example:
    /// ```swift
    /// try await orion.setRIT(RITXITState(enabled: true, offset: 100))  // *RMR100
    /// ```
    public func setRIT(_ state: RITXITState) async throws {
        try await setClarifier("R", state)
    }

    /// Reads the main-receiver RIT offset (`?RMR`); 0 reads as off.
    ///
    /// - Returns: The offset, enabled when non-zero.
    /// - Throws: `RigError.unsupportedOperation` on the Eagle,
    ///   `RigError.invalidResponse` for a malformed reply, or a transport error.
    public func getRIT() async throws -> RITXITState {
        try await clarifier("R")
    }

    /// Sets the XIT offset (`*RMX`, main transmitter); disabled writes 0.
    ///
    /// - Parameter state: Offset in Hz, ±8000.
    /// - Throws: `RigError.unsupportedOperation` on the Eagle,
    ///   `RigError.invalidParameter` for an offset out of range, or a
    ///   transport error.
    public func setXIT(_ state: RITXITState) async throws {
        try await setClarifier("X", state)
    }

    /// Reads the XIT offset (`?RMX`); 0 reads as off.
    ///
    /// - Returns: The offset, enabled when non-zero.
    /// - Throws: `RigError.unsupportedOperation` on the Eagle,
    ///   `RigError.invalidResponse` for a malformed reply, or a transport error.
    public func getXIT() async throws -> RITXITState {
        try await clarifier("X")
    }

    private func requireClarifier() throws {
        guard radioModel != .eagle else {
            throw RigError.unsupportedOperation("The Eagle has no RIT or XIT over CAT")
        }
    }

    private func setClarifier(_ kind: Character, _ state: RITXITState) async throws {
        try requireClarifier()
        let hz = state.enabled ? state.offset : 0
        guard abs(hz) <= 8000 else {
            throw RigError.invalidParameter("Offset \(hz) Hz is outside ±8000 Hz")
        }
        try await withCATTransaction { try await sendSet(Array("RM\(kind)\(hz)".utf8)) }
    }

    private func clarifier(_ kind: Character) async throws -> RITXITState {
        try requireClarifier()
        return try await withCATTransaction {
            try await sendQuery(Array("RM\(kind)".utf8))
            let reply = try await readResponse()
            guard let text = String(bytes: reply, encoding: .ascii), text.hasPrefix("RM\(kind)"),
                  let hz = Int(text.dropFirst(3)) else { throw RigError.invalidResponse }
            return RITXITState(enabled: hz != 0, offset: hz)
        }
    }
}
