import Foundation

// MARK: - Memory channel selection (newcat_get_mem, ftx1_set_mem / ftx1_get_mem)
//
// Hamlib `newcat.c` `newcat_get_mem`: `MC;` -> `MCnnn`, channel parsed after
// the two-letter prefix. FTX-1 (`ftx1/ftx1_mem.c:77-143`): `MC%06d` to select
// (1...117, no validation read) and `MC<0|1>;` -> `MCnnnnnn` to read, where
// 0 is Main and 1 is Sub.
//
// `newcat_set_mem` for every other model first reads the target channel with
// `newcat_get_channel` and refuses an empty one, then toggles VFO/memory mode.
// That needs channel reads (Milestone 5 channel slice), so selecting a channel
// on those models throws `unsupportedOperation` for now. The cursor can be
// read on all of them.
//
// Hamlib's FTX-1 backend also remembers that `MC` entered Memory mode and sends
// `VM000;` before the next VFO setter. We keep no such state; the radio keeps
// answering `?;` to FA/OS sets while Main is in Memory mode.

extension YaesuCATProtocol: SupportsMemorySelection {

    public func selectMemoryChannel(_ number: Int, vfo: VFO?) async throws {
        guard quirks.usesFTX1PowerCommands else {
            throw RigError.unsupportedOperation(
                "Selecting a memory channel needs the channel-read validation newcat_set_mem performs; not implemented yet"
            )
        }
        guard (1...117).contains(number) else {
            throw RigError.invalidParameter("FTX-1 memory channel must be 1...117")
        }
        try await withCATTransaction {
            try await sendSetCommand(String(format: "MC%06d", number))
        }
    }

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
}
