import Foundation

// MARK: - set_mem / get_mem (tmd710_set_mem / tmd710_get_mem, tmd710.c:2146)
//
//   set  `MR <band>,%03d`   reply is the echo (kenwood_safe_transaction, 8 chars)
//   get  `MR <band>`        reply `MR <band>,<ch>`, parsed with "MR %*d,%d"
//
// For the current VFO Hamlib asks the radio which band is in control (`BC`,
// tmd710_get_vfo_num); for an explicit VFO it still uses its own cached VFO
// state rather than the argument. This port has no such cache, so the control
// band is always read from the radio. Hamlib does not range-check the channel;
// the `%03d` field is, so 0...999 here.

extension TMFamilyCAT: SupportsMemorySelection {

    /// Selects a memory channel (rigctld `E`, Hamlib `set_mem`).
    ///
    /// - Parameters:
    ///   - number: Channel number in the radio's own numbering.
    ///   - vfo: Receiver to select on, or `nil` for the current one.
    /// - Throws: ``RigError`` if the radio or the number is not supported, or the radio rejects it.
    public func selectMemoryChannel(_ number: Int, vfo: VFO?) async throws {
        guard (0...999).contains(number) else {
            throw RigError.invalidParameter("Memory channel must be 0...999")
        }
        try await withCATTransaction {
            let band = try await controlBandInTransaction() == .b ? 1 : 0
            try await sendEchoedCommand(String(format: "MR %d,%03d", band, number))
        }
    }

    /// Reads the selected memory channel (rigctld `e`, Hamlib `get_mem`).
    ///
    /// - Parameter vfo: Receiver to read, or `nil` for the current one.
    /// - Returns: The channel number.
    /// - Throws: ``RigError`` if the radio cannot report it or the reply is invalid.
    public func selectedMemoryChannel(vfo: VFO?) async throws -> Int {
        try await withCATTransaction {
            let band = try await controlBandInTransaction() == .b ? 1 : 0
            try await sendCommand("MR \(band)")
            let reply = try await receiveResponse()
            let parts = reply.dropFirst(3).split(separator: ",", omittingEmptySubsequences: false)
            guard reply.hasPrefix("MR "), parts.count == 2, parts[1].allSatisfy({ $0.isASCII && $0.isNumber }),
                  let channel = Int(parts[1]) else { throw RigError.invalidResponse }
            return channel
        }
    }
}
