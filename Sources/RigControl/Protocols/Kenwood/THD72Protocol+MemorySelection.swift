import Foundation

// MARK: - set_mem / get_mem (thd72_set_mem / thd74_set_mem, thd72.c:1225, thd74.c:1890)
//
//   set  `MR <band>,%03d`        thd72 sends it as is; thd74 refuses 0...999 violations
//   get  `MR <band>` -> `MR <band>,<ch>`
//
// The band is the VFO argument (`thd72_vfoc` / `thd74_vfoc`): A/Main is 0, B/Sub 1,
// and the current VFO is the band this actor last selected. thd74 checks that the
// reply names the band it asked for and a channel in 0...999 (thd74.c:1936, RIG_EPROTO);
// thd72 just `sscanf`s the channel after the comma (thd72.c:1264). Both models share
// one implementation, keyed on `family`. The D72 range check is the 3-digit field.

extension THD72Protocol: SupportsMemorySelection {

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
            let band = memoryBand(vfo)
            let command = String(format: "MR %@,%03d", band, number)
            try await sendCommand(command)
            let reply = try await receiveResponse()
            guard !["?", "N", "E"].contains(reply) else {
                throw RigError.commandFailed("Radio rejected \(command)")
            }
        }
    }

    /// Reads the selected memory channel (rigctld `e`, Hamlib `get_mem`).
    ///
    /// - Parameter vfo: Receiver to read, or `nil` for the current one.
    /// - Returns: The channel number.
    /// - Throws: ``RigError`` if the radio cannot report it or the reply is invalid.
    public func selectedMemoryChannel(vfo: VFO?) async throws -> Int {
        try await withCATTransaction {
            let band = memoryBand(vfo)
            try await sendCommand("MR " + band)
            let reply = try await receiveResponse()
            let parts = reply.dropFirst(3).split(separator: ",", omittingEmptySubsequences: false)
            guard reply.hasPrefix("MR "), parts.count == 2, let channel = Int(parts[1]),
                  parts[1].allSatisfy({ $0.isASCII && $0.isNumber }) else { throw RigError.invalidResponse }
            if family == .thd74 {
                guard String(parts[0]) == band, (0...999).contains(channel) else { throw RigError.invalidResponse }
            }
            return channel
        }
    }

    private func memoryBand(_ vfo: VFO?) -> String {
        vfoCharacter(vfo ?? selectedBand)
    }
}
