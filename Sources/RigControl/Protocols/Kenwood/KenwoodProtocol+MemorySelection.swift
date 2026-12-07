import Foundation

// MARK: - Memory channel selection (kenwood_set_mem / kenwood_get_mem)
//
// Hamlib `kenwood.c:6419-6560`, upstream `bdd8272`:
//   set  `MC %02d`            (b = bank space, mm = channel)
//        TS-990S `MN<0|1>%03d` (0 = Main, 1 = Sub)
//   get  `MC;` -> `MCbmm`, channel from the two characters after `MC`
//        TS-990S `MN<0|1>;` -> `MN<0|1>nnn`
//        `kenwood_get_mem_if` models (TS-450S, 690S, 850S, 940S): channel is
//        characters 26-27 of the 37-character `IF` reply (`kenwood.c:6553`).
// The TS-990S names its receiver; with none given Hamlib asks `CB;`
// (`kenwood_get_vfo_main_sub`, `kenwood.c:2094`).
//
// Divergence: Hamlib parses the reply with `atoi`, which turns garbage into
// channel 0. A reply that is not numeric throws `invalidResponse` here.

extension KenwoodProtocol: SupportsMemorySelection {

    /// Selects a memory channel (rigctld `E`, Hamlib `set_mem`).
    ///
    /// - Parameters:
    ///   - number: Channel number in the radio's own numbering.
    ///   - vfo: Receiver to select on, or `nil` for the current one.
    /// - Throws: ``RigError`` if the radio or the number is not supported, or the radio rejects it.
    public func selectMemoryChannel(_ number: Int, vfo: VFO?) async throws {
        guard (0...999).contains(number) else {
            throw RigError.invalidParameter("Kenwood memory channel must be 0...999")
        }
        try await withCATTransaction {
            if receiverSettingsModel == .ts990s {
                let receiver = try await memoryReceiverDigit(vfo)
                try await sendSetCommand(String(format: "MN%@%03d", receiver, number))
            } else {
                try await sendSetCommand(String(format: "MC %02d", number))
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
            if readsMemoryChannelFromIF {
                try await sendCommand("IF")
                let reply = try await receiveResponse()
                guard reply.count == 37, reply.hasPrefix("IF") else { throw RigError.invalidResponse }
                let digits = Array(reply)[26..<28]
                guard digits.allSatisfy({ $0.isASCII && $0.isNumber }), let channel = Int(String(digits)) else {
                    throw RigError.invalidResponse
                }
                return channel
            }
            if receiverSettingsModel == .ts990s {
                let receiver = try await memoryReceiverDigit(vfo)
                try await sendCommand("MN" + receiver)
                return try parseMemoryReply(try await receiveResponse(), prefix: "MN" + receiver, count: 6)
            }
            try await sendCommand("MC")
            return try parseMemoryReply(try await receiveResponse(), prefix: "MC", count: 5)
        }
    }

    /// `0` Main / `1` Sub; the current receiver is read with `CB;`.
    private func memoryReceiverDigit(_ vfo: VFO?) async throws -> String {
        switch vfo {
        case .a?, .main?: return "0"
        case .b?, .sub?: return "1"
        case nil:
            try await sendCommand("CB")
            let reply = try await receiveResponse()
            guard reply.count == 3, reply.hasPrefix("CB") else { throw RigError.invalidResponse }
            return reply.hasSuffix("1") ? "1" : "0"
        }
    }

    private func parseMemoryReply(_ reply: String, prefix: String, count: Int) throws -> Int {
        guard reply.count == count, reply.hasPrefix(prefix) else { throw RigError.invalidResponse }
        let field = reply.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
        guard !field.isEmpty, field.allSatisfy({ $0.isASCII && $0.isNumber }), let channel = Int(field) else {
            throw RigError.invalidResponse
        }
        return channel
    }
}
