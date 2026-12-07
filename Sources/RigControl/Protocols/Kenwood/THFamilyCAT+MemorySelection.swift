import Foundation

// MARK: - set_mem / get_mem (th_set_mem / th_get_mem, th.c:1700 / th.c:1741)
//
// TH-F6A and TH-F7E. Both first put the display in memory mode with
// `rig_set_vfo(RIG_VFO_MEM)` (th_set_vfo, th.c:411): `BC` is read for the
// control band, then `VMC <band>,1` is sent (`,2` on other models).
//
//   set  `MC <0|1>,%03d`         after the VMC; the VFO argument picks 0 (A) or 1 (B)
//   get  `MC <0|1>`  -> `MC <band>,<ch>`, the channel read from index 5
//
// get_mem returns to the VFO afterwards with `BC <band>` (th.c:1793). Hamlib
// sends `BC 0` for its cached VFO A; this port restores the band it read,
// which is the same radio state in the default case and does not move the
// control band when the user is on B. Hamlib's `th_get_mem` also skips the
// switch to memory when its cache already says memory; there is no cache here,
// so it always switches. Selecting a VFO is not possible on these radios
// (`selectVFO` is front-panel only), so a nil VFO is band A as Hamlib's default.

extension THFamilyCAT: SupportsMemorySelection {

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
            _ = try await enterMemoryMode()
            try await sendEchoedMemoryCommand(String(format: "MC %@,%03d", Self.memoryBand(vfo), number))
        }
    }

    /// Reads the selected memory channel (rigctld `e`, Hamlib `get_mem`).
    ///
    /// - Parameter vfo: Receiver to read, or `nil` for the current one.
    /// - Returns: The channel number.
    /// - Throws: ``RigError`` if the radio cannot report it or the reply is invalid.
    public func selectedMemoryChannel(vfo: VFO?) async throws -> Int {
        try await withCATTransaction {
            let band = try await enterMemoryMode()
            try await sendCommand("MC " + Self.memoryBand(vfo))
            let reply = try await receiveResponse()
            let parts = reply.dropFirst(3).split(separator: ",", omittingEmptySubsequences: false)
            guard reply.hasPrefix("MC "), parts.count == 2, parts[1].allSatisfy({ $0.isASCII && $0.isNumber }),
                  let channel = Int(parts[1]) else { throw RigError.invalidResponse }
            try await sendEchoedMemoryCommand("BC " + band)
            return channel
        }
    }

    private static func memoryBand(_ vfo: VFO?) -> String {
        vfo == .b || vfo == .sub ? "1" : "0"
    }

    /// `th_set_vfo(RIG_VFO_MEM)`: read the control band, then `VMC <band>,1`.
    /// - Returns: The band digit the radio reported.
    private func enterMemoryMode() async throws -> String {
        try await sendCommand("BC")
        let reply = try await receiveResponse()
        let characters = Array(reply)
        guard reply.hasPrefix("BC "), characters.count > 3, ["0", "1"].contains(characters[3]) else {
            throw RigError.invalidResponse
        }
        let band = String(characters[3])
        try await sendEchoedMemoryCommand("VMC \(band),1")
        return band
    }

    private func sendEchoedMemoryCommand(_ command: String) async throws {
        try await sendCommand(command)
        let reply = try await receiveResponse()
        guard !["?", "N", "E"].contains(reply) else {
            throw RigError.commandFailed("Radio rejected \(command)")
        }
    }
}
