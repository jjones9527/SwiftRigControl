import Foundation

// MARK: - set_mem / get_mem (tt565_set_mem, tt565_get_mem)
//
// Hamlib orion.c:1916 stores the channel in `priv->ch` and returns RIG_OK
// without any I/O; tt565_get_mem returns it (orion.c:1931). The number only
// matters to `TO_VFO` / `FROM_VFO` (`*KR` / `*KW`, orion.c:1963). Hamlib does
// not range-check it; negative numbers are rejected here because `%d` of one
// would put a minus sign into the frame.

extension TenTecOrionProtocol: SupportsMemorySelection {

    public func selectMemoryChannel(_ number: Int, vfo: VFO?) async throws {
        guard number >= 0 else { throw RigError.invalidParameter("Memory channel must not be negative") }
        memoryChannel = number
    }

    public func selectedMemoryChannel(vfo: VFO?) async throws -> Int {
        memoryChannel
    }
}
