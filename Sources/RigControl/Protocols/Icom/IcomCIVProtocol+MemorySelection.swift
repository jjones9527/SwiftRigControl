import Foundation

// MARK: - Memory channel selection (icom_set_mem)
//
// Hamlib `icom.c:8608-8633`: `08 <channel>` with the channel as big-endian
// BCD, one byte below 100 and two bytes from 100 up. No Icom backend has a
// `get_mem`, so the cursor cannot be read back. The memory-channel paths in
// `+MemoryChannels` send `08` with the channel always as two bytes (the
// IC-7600 manual's `0001`-`0099`, Hamlib `ic746.c:1108`); this rigctld `E`
// path keeps Hamlib's `icom_set_mem` form.

extension IcomCIVProtocol: SupportsMemorySelection {

    /// Selects a memory channel (rigctld `E`, Hamlib `set_mem`).
    ///
    /// - Parameters:
    ///   - number: Channel number in the radio's own numbering.
    ///   - vfo: Receiver to select on, or `nil` for the current one.
    /// - Throws: ``RigError`` if the radio or the number is not supported, or the radio rejects it.
    public func selectMemoryChannel(_ number: Int, vfo: VFO?) async throws {
        guard (0...9999).contains(number) else {
            throw RigError.invalidParameter("Icom memory channel must be 0...9999")
        }
        try await withCATTransaction {
            let frame = CIVFrame(
                to: civAddress,
                command: [CIVFrame.Command.selectMemory],
                data: Self.selectionBCD(number)
            )
            try await sendFrame(frame)
            let response = try await receiveFrame()
            guard response.isAck else {
                throw RigError.commandFailed("Radio rejected memory channel \(number)")
            }
        }
    }

    /// Reads the selected memory channel (rigctld `e`, Hamlib `get_mem`).
    ///
    /// - Parameter vfo: Receiver to read, or `nil` for the current one.
    /// - Returns: The channel number.
    /// - Throws: ``RigError`` if the radio cannot report it or the reply is invalid.
    public func selectedMemoryChannel(vfo: VFO?) async throws -> Int {
        throw RigError.unsupportedOperation("Icom radios cannot report the selected memory channel")
    }

    /// Big-endian BCD, `to_bcd_be(buf, ch, len * 2)` with `len = ch < 100 ? 1 : 2`.
    static func selectionBCD(_ number: Int) -> [UInt8] {
        let high = UInt8((number / 1000 % 10) << 4 | (number / 100 % 10))
        let low = UInt8((number / 10 % 10) << 4 | (number % 10))
        return number < 100 ? [low] : [high, low]
    }
}
