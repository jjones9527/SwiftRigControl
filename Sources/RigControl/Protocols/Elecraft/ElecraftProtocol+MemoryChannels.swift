import Foundation

// MARK: - Memory channels
//
// Hamlib has no Elecraft memory routine of any kind: no `get_channel`,
// `set_channel`, `set_mem` or `get_mem` in k3.c (K3, K3S, K4, KX3, KX2) or k2.c,
// and no MEM rows in their chan_lists, only CW and voice message slots
// (k3.c:273-277, 436-440, 611-615, 772-776, 931-934 at ba5c3640c). The K3
// family's `MC` command selects a memory (recall); nothing over CAT reads or
// writes a memory's contents. So `getMemoryChannel` / `setMemoryChannel`
// throw `unsupportedOperation`, as they always did on the K2. Through v1.6.0
// `setMemoryChannel` sent `MCnnn;` and `getMemoryChannel` read `MC;` plus the
// VFO; those are now ``ElecraftProtocol/recallMemoryChannel(_:)`` and
// ``ElecraftProtocol/currentMemoryChannel()``.

extension ElecraftProtocol: ReportsMemoryContentAccess {

    var memoryContentAccess: MemoryContentAccess { .none }

    private static let noContentAccess =
        "Elecraft CAT cannot read or write a memory channel's contents; "
        + "recall one with ElecraftProtocol.recallMemoryChannel(_:)"

    /// Recalls memory channel `number` (K3 family `MCnnn;`).
    ///
    /// Regular memories are 000-099 and the per-band quick memories M1-M4 are
    /// `100 + band × 4 + (Mn - 1)`, up to 199 for band 24 (K3S/K3/KX3/KX2
    /// Programmer's Reference rev. G4, MC, p. 15). The radio ignores a set to an
    /// invalid memory. Hamlib has no Elecraft `set_mem` (`rigs/kenwood/k3.c`,
    /// `k2.c` at ba5c3640c), so this follows the reference. The K4 reference
    /// lists `MC` as pending; the K3 range is assumed there.
    ///
    /// ```swift
    /// try await elecraft.recallMemoryChannel(5)
    /// ```
    ///
    /// - Parameter number: Memory number, 0 ... 199.
    /// - Throws: `RigError.unsupportedOperation` on the K2, whose KIO2 reference
    ///   (rev E) has no `MC` command; `RigError.invalidParameter` outside 0 ... 199.
    public func recallMemoryChannel(_ number: Int) async throws {
        try requireMemoryChannelCommand()
        // Through v1.6.0 channel 0 was refused and 200-999 were sent.
        guard (0...199).contains(number) else {
            throw RigError.invalidParameter("Memory channel must be 0–199 (got \(number))")
        }
        try await withCATTransaction {
            try await sendSetCommand(String(format: "MC%03d", number))
        }
    }

    /// Reads the number of the memory last recalled (K3 family `MC;`).
    ///
    /// ```swift
    /// let memory = try await elecraft.currentMemoryChannel()
    /// ```
    ///
    /// - Returns: The memory number the radio reports.
    /// - Throws: `RigError.unsupportedOperation` on the K2 (no `MC` in KIO2
    ///   rev E); `RigError.invalidResponse` for a reply that is not `MCnnn`.
    public func currentMemoryChannel() async throws -> Int {
        try requireMemoryChannelCommand()
        return try await withCATTransaction {
            try await sendCommand("MC")
            let response = try await receiveResponse()
            guard response.hasPrefix("MC"), response.count >= 5,
                  let number = Int(response.dropFirst(2).prefix(3)) else {
                throw RigError.invalidResponse
            }
            return number
        }
    }

    /// The KIO2 reference (K2, rev E) has no `MC` command, so a K2 would
    /// ignore `MCnnn;` (sets are not confirmed on the K2) or answer `MC;`
    /// with an error. Through v1.6.0 both were sent.
    private func requireMemoryChannelCommand() throws {
        if isK2 {
            throw RigError.unsupportedOperation("The K2 has no memory-channel CAT command (KIO2 rev E)")
        }
    }

    /// Not available: Elecraft CAT has no memory-content write. Use
    /// ``recallMemoryChannel(_:)`` to select a memory.
    ///
    /// - Parameter channel: Ignored.
    /// - Throws: `RigError.unsupportedOperation` always, before any I/O.
    public func setMemoryChannel(_ channel: MemoryChannel) async throws {
        throw RigError.unsupportedOperation(Self.noContentAccess)
    }

    /// Not available: Elecraft CAT has no memory-content read. Use
    /// ``currentMemoryChannel()`` for the number of the memory last recalled.
    ///
    /// - Parameter number: Ignored.
    /// - Returns: Never returns.
    /// - Throws: `RigError.unsupportedOperation` always, before any I/O.
    public func getMemoryChannel(_ number: Int) async throws -> MemoryChannel {
        throw RigError.unsupportedOperation(Self.noContentAccess)
    }

    /// Returns the number of regular memories: 100 on the K3, K3S, K4, KX3
    /// and KX2, 0 on the K2.
    ///
    /// K3 family: the regular memories are 000-099. ``recallMemoryChannel(_:)``
    /// also accepts 100-199, but those numbers are the per-band quick memories
    /// M1-M4 (`100 + band × 4 + (Mn - 1)`, K3S/K3/KX3/KX2 Programmer's
    /// Reference rev. G4, MC, p. 15), special channels this count leaves out,
    /// as ``RigController/memoryChannelCount()`` allows. The block is numbered
    /// by band, so counting it as 100 more memories would assume every band
    /// number in 0-24 has quick memories, which is not established here (the
    /// reference PDF is not in the repository). Hamlib offers no figure: its K3,
    /// K3S, K4, KX3 and KX2 chan_lists have no memory rows at all, only CW and
    /// voice message slots (k3.c:273-277, 436-440, 611-615, 772-776, 931-934
    /// at ba5c3640c). The count is informational: no memory's contents can be
    /// read or written over CAT.
    ///
    /// The K2 reports 0: its ten front-panel memories have no CAT command
    /// (KIO2 rev E has no `MC`), so none are reachable, and 0 is what the Icom
    /// models without a CAT channel list report (IC-R6). Hamlib's K2 lists no
    /// memory channels either, only CW message slots (`k2.c:165-168` at
    /// ba5c3640c).
    ///
    /// - Returns: Memory channel count
    public func getMemoryChannelCount() async throws -> Int {
        isK2 ? 0 : 100
    }

    /// Clears a memory channel.
    ///
    /// Elecraft CAT does not provide a dedicated memory-clear command over serial.
    ///
    /// - Parameter number: The channel to clear.
    /// - Throws: `RigError.unsupportedOperation` always.
    public func clearMemoryChannel(_ number: Int) async throws {
        throw RigError.unsupportedOperation("Memory channel clear is not supported via Elecraft CAT protocol")
    }
}
