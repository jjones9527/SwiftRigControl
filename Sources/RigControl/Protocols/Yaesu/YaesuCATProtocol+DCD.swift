extension YaesuCATProtocol: SupportsDCD {
    /// Only the FTX-1 has a verified implemented DCD query in this adapter.
    public var supportsDCD: Bool { receiverSettingsModel == .ftx1 }

    /// Reads FTX-1 receive information P8 (squelch open).
    /// - Parameter vfo: A/Main or B/Sub receiver to query.
    /// - Returns: True when RI P8 is exactly 1.
    /// - Throws: Unsupported model, malformed-response or transport errors.
    public func getDCD(vfo: VFO) async throws -> Bool {
        try await withCATTransaction {
            guard supportsDCD else { throw RigError.unsupportedOperation("No Yaesu newcat DCD mapping for this model") }
            // Hamlib 49d0aeb ftx1_tx.c:586-642: VFO is in the request,
            // not echoed in RI's eight status digits.
            try await sendCommand("RI\(vfo == .b || vfo == .sub ? 1 : 0)")
            let reply = try await receiveResponse()
            guard reply.hasPrefix("RI"), reply.count == 10,
                  reply.dropFirst(2).utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }),
                  reply.last == "0" || reply.last == "1" else { throw RigError.invalidResponse }
            return reply.last == "1"
        }
    }
}
