import Foundation

// MARK: - Memory channel contents (SupportsMemoryChannels)
//
// TM-D710(G) and TM-V71(A), built only on the port of Hamlib's `tmd710_get_channel`
// (`TMFamilyCAT+ChannelRead.swift`; ba5c3640c). `MemoryChannel` covers the normal
// memories 0-199 (tmd710.c:303-304, 461-462).
//
//   read   `ME %03d` then `MN %03d`. `N` to `ME` is an empty channel, reported as
//          `commandFailed` so an export skips it. Hamlib parses the name with
//          `%d,%30s` and fails the whole read when it is empty (tmd710.c:909-915).
//          Divergence: here an empty name field (`MN 005,`) or an `N` to `MN`, after
//          a clean `ME`, is an unnamed channel, so a backup keeps it
//          (`TMFamilyCAT+ChannelRead.swift`). The rigctld read keeps Hamlib's failure.
//   write  None here. `tmd710_set_channel` refuses a tuning step outside its table
//          (`tmd710_find_tuning_step_index`, tmd710.c:1651-1675), and `MemoryChannel`
//          carries no step, so no import could succeed.
//
// The record's tone and CTCSS numbers are read whether or not the tone is on; a read
// keeps the tone only when TONE is on and the squelch tone only when TSQL is. The
// transmit frequency field is not a split in Hamlib's reading and is dropped.

extension TMFamilyCAT: SupportsMemoryChannels, ReportsMemoryContentAccess {

    var memoryContentAccess: MemoryContentAccess {
        MemoryContentAccess(read: true, write: false, clear: false)
    }

    /// The normal memories (chan_list MEM row).
    static let memoryChannels = 0...199

    /// Not available: Hamlib's TM write needs a tuning step, which ``MemoryChannel``
    /// does not carry (see the file comment).
    ///
    /// - Parameter channel: Ignored.
    /// - Throws: `RigError.unsupportedOperation` always, before any I/O.
    public func setMemoryChannel(_ channel: MemoryChannel) async throws {
        throw RigError.unsupportedOperation(
            "TM-D710/TM-V71 memory writes need a tuning step, which MemoryChannel does not carry")
    }

    /// Reads memory `number`'s stored contents (`ME`, then `MN` for the name), without
    /// selecting it.
    ///
    /// ```swift
    /// let channel = try await tmd710.getMemoryChannel(5)
    /// ```
    ///
    /// - Parameter number: Memory number, 0 ... 199.
    /// - Returns: The stored channel.
    /// - Throws: `RigError.commandFailed` for an empty channel (the radio answers `N`)
    ///   or an undecodable record (a channel without a name reads with no name);
    ///   `RigError.invalidParameter` outside 0 ... 199.
    public func getMemoryChannel(_ number: Int) async throws -> MemoryChannel {
        guard Self.memoryChannels.contains(number) else {
            throw RigError.invalidParameter("Memory channel must be 0...199")
        }
        guard var native = try await readChannelContents(number, allowsMissingName: true) else {
            throw RigError.commandFailed("Memory channel \(number) is empty")
        }
        if !native.functions.contains("TONE") { native.ctcssTone = 0 }
        if !native.functions.contains("TSQL") { native.ctcssSquelch = 0 }
        return try MemoryChannel(native: native)
    }

    /// Returns 200, the memories 0 ... 199.
    ///
    /// - Returns: Memory channel count.
    public func getMemoryChannelCount() async throws -> Int {
        Self.memoryChannels.count
    }

    /// Not available: Hamlib's TM backend has no channel erase.
    ///
    /// - Parameter number: Ignored.
    /// - Throws: `RigError.unsupportedOperation` always, before any I/O.
    public func clearMemoryChannel(_ number: Int) async throws {
        throw RigError.unsupportedOperation("Memory channels cannot be cleared over CAT on the TM-D710/TM-V71")
    }
}
