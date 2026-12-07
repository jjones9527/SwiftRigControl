import Foundation

// MARK: - Memory channel selection (newcat_get_mem, ftx1_set_mem / ftx1_get_mem)
//
// Hamlib `newcat.c` `newcat_get_mem`: `MC;` -> `MCnnn`, channel parsed after
// the two-letter prefix. FTX-1 (`ftx1/ftx1_mem.c:77-143`): `MC%06d` to select
// (1...117, no validation read) and `MC<0|1>;` -> `MCnnnnnn` to read, where
// 0 is Main and 1 is Sub.
//
// `newcat_set_mem` (newcat.c:7401) for every other model:
//  1. looks the channel up in the chan_list (outside it: RIG_ENAVAIL);
//  2. reads it with `newcat_get_channel` (`MT%03d;` on FT-991/FT-991A, FT-710
//     and FTDX-101D/MP, else `MR%03d;`, newcat.c:7963); a `?;` or a frequency
//     of 1 Hz or less is an empty channel and RIG_EINVAL;
//  3. sends `MC%03d;`;
//  4. for VFO A / Main sends `VM;` (newcat_vfomem_toggle) to jump back from
//     the memory channel; VFO B / Sub is RIG_ENTARGET.
// The `VM` command table check (`newcat_valid_command`) is not modelled.
//
// Hamlib's FTX-1 backend also remembers that `MC` entered Memory mode and sends
// `VM000;` before the next VFO setter. We keep no such state; the radio keeps
// answering `?;` to FA/OS sets while Main is in Memory mode.

extension YaesuCATProtocol: SupportsMemorySelection {

    /// Selects a memory channel (rigctld `E`, Hamlib `set_mem`).
    ///
    /// - Parameters:
    ///   - number: Channel number in the radio's own numbering.
    ///   - vfo: Receiver to select on, or `nil` for the current one.
    /// - Throws: ``RigError`` if the radio or the number is not supported, or the radio rejects it.
    public func selectMemoryChannel(_ number: Int, vfo: VFO?) async throws {
        guard quirks.usesFTX1PowerCommands else {
            try await selectNewcatMemoryChannel(number, vfo: vfo)
            return
        }
        guard (1...117).contains(number) else {
            throw RigError.invalidParameter("FTX-1 memory channel must be 1...117")
        }
        try await withCATTransaction {
            try await sendSetCommand(String(format: "MC%06d", number))
        }
    }

    /// Reads the selected memory channel (rigctld `e`, Hamlib `get_mem`).
    ///
    /// - Parameter vfo: Receiver to read, or `nil` for the current one.
    /// - Returns: The channel number.
    /// - Throws: ``RigError`` if the radio cannot report it or the reply is invalid.
    public func selectedMemoryChannel(vfo: VFO?) async throws -> Int {
        try await withCATTransaction {
            if quirks.usesFTX1PowerCommands {
                let receiver = (vfo == .b || vfo == .sub) ? "1" : "0"
                try await sendCommand("MC" + receiver)
                let reply = try await receiveResponse()
                guard reply.count >= 8, reply.hasPrefix("MC") else { throw RigError.invalidResponse }
                return try Self.memoryNumber(reply.dropFirst(2).prefix(6))
            }
            try await sendCommand("MC")
            let reply = try await receiveResponse()
            guard reply.hasPrefix("MC") else { throw RigError.invalidResponse }
            return try Self.memoryNumber(reply.dropFirst(2))
        }
    }

    private static func memoryNumber(_ digits: Substring) throws -> Int {
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(digits) else {
            throw RigError.invalidResponse
        }
        return number
    }

    /// `newcat_set_mem` for the non-FTX-1 models; see the file header.
    private func selectNewcatMemoryChannel(_ number: Int, vfo: VFO?) async throws {
        guard let model = receiverSettingsModel else {
            throw RigError.unsupportedOperation("Memory selection needs a known Yaesu model")
        }
        // newcat.c:7943: a channel outside every chan_list row is RIG_ENAVAIL.
        guard let rows = HamlibChannelManifest.entries["Yaesu " + model.rawValue],
              rows.contains(where: { number >= $0.first && number <= $0.last }) else {
            throw RigError.unsupportedOperation("Channel \(number) is outside \(model.rawValue)'s memory list")
        }
        if vfo == .b || vfo == .sub {
            // newcat.c:7478: memory selection only works from VFO A.
            throw RigError.unsupportedOperation("Memory selection only works with VFO A on \(model.rawValue)")
        }
        try await withCATTransaction {
            let readCommand = [.ft991, .ft991a, .ft710, .ftdx101d, .ftdx101mp].contains(model) ? "MT" : "MR"
            try await sendCommand(String(format: "%@%03d", readCommand, number))
            let reply = try await receiveResponse()
            // newcat.c:7984: a rejected read is an empty channel (frequency 0).
            guard reply != "?" else { throw RigError.invalidParameter("Memory channel \(number) is empty") }
            guard Self.channelFrequency(reply) > 1 else { throw RigError.invalidParameter("Memory channel \(number) is empty") }
            try await sendSetCommand(String(format: "MC%03d", number))
            // newcat.c:7498: leave memory mode again when called from VFO A.
            try await sendSetCommand("VM")
        }
    }

    /// The frequency of an `MR`/`MT` reply (newcat.c:8081): digits from index 5
    /// up to the clarifier sign, which is at 13 (8-digit frequency) or 14 (9-digit).
    static func channelFrequency(_ reply: String) -> UInt64 {
        let characters = Array(reply)
        guard characters.count > 14, reply.hasPrefix("M") else { return 0 }
        let end = ["+", "-"].contains(characters[13]) ? 13 : 14
        return UInt64(String(characters[5..<end])) ?? 0
    }
}
