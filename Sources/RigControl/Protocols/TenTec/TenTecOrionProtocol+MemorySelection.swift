import Foundation

// MARK: - set_mem / get_mem (tt565_set_mem, tt565_get_mem)
//
// Hamlib orion.c:1916 stores the channel in `priv->ch` and returns RIG_OK
// without any I/O; tt565_get_mem returns it (orion.c:1931). The number only
// matters to `TO_VFO` / `FROM_VFO` (`*KR` / `*KW`, orion.c:1963). Hamlib does
// not range-check it; negative numbers are rejected here because `%d` of one
// would put a minus sign into the frame.

extension TenTecOrionProtocol: SupportsMemorySelection {

    /// Selects a memory channel (rigctld `E`, Hamlib `set_mem`).
    ///
    /// - Parameters:
    ///   - number: Channel number in the radio's own numbering.
    ///   - vfo: Receiver to select on, or `nil` for the current one.
    /// - Throws: ``RigError`` if the radio or the number is not supported, or the radio rejects it.
    public func selectMemoryChannel(_ number: Int, vfo: VFO?) async throws {
        guard number >= 0 else { throw RigError.invalidParameter("Memory channel must not be negative") }
        memoryChannel = number
    }

    /// Reads the selected memory channel (rigctld `e`, Hamlib `get_mem`).
    ///
    /// - Parameter vfo: Receiver to read, or `nil` for the current one.
    /// - Returns: The channel number.
    /// - Throws: ``RigError`` if the radio cannot report it or the reply is invalid.
    public func selectedMemoryChannel(vfo: VFO?) async throws -> Int {
        memoryChannel
    }
}
