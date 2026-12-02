extension KenwoodProtocol {
    /// Dedicated TS-570D/S path, Hamlib 49d0aeb ts570.c:518-563.
    /// Keep memory selectors representable here so Boolean split reads work
    /// even when the public VFO type cannot express the transmit identity.
    func ts570SplitStatus() async throws -> (enabled: Bool, transmitCode: Character) {
        try await sendCommand("FR")
        let receive = try await receiveResponse()
        let receiveCode = try ts570Selector(receive, command: "FR")
        try await sendCommand("FT")
        let transmit = try await receiveResponse()
        let transmitCode = try ts570Selector(transmit, command: "FT")
        return (receiveCode != transmitCode, transmitCode)
    }

    private func ts570Selector(_ reply: String, command: String) throws -> Character {
        guard reply.count == 3, reply.hasPrefix(command), let code = reply.last,
              code == "0" || code == "1" || code == "2" else { throw RigError.invalidResponse }
        return code
    }
}
