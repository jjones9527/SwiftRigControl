extension THFamilyCAT: SupportsDCD {
    /// Reads the explicitly addressed band's carrier/squelch indication.
    /// - Parameter vfo: A/Main for band 0, B/Sub for band 1.
    /// - Returns: True when the addressed band reports an open squelch.
    /// - Throws: Rejection, malformed-response or transport errors.
    public func getDCD(vfo: VFO) async throws -> Bool {
        try await withCATTransaction {
            // Hamlib 49d0aeb: th.c:1813 and tmd710.c:2395.
            let band = (vfo == .b || vfo == .sub) ? "1" : "0"
            try await sendCommand("BY \(band)")
            let reply = try await receiveResponse()
            if reply == "?" || reply == "N" { throw RigError.commandFailed(reply) }
            guard reply == "BY \(band),0" || reply == "BY \(band),1" else {
                throw RigError.invalidResponse
            }
            return reply == "BY \(band),1"
        }
    }
}
