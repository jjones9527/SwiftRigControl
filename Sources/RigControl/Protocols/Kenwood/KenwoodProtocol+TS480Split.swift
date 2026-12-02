extension KenwoodProtocol {
    // Kenwood TS-480 PC Control Command Reference, printed pp. 9–11:
    // FR/FT identify RX/TX; FR2 makes FT invalid. IF P12 is independent split.
    func ts480SplitRouting() async throws -> (enabled: Bool, txVFO: VFO) {
        try await sendCommand("FR")
        let receive = try ts480Selector(try await receiveResponse(), command: "FR")
        guard receive != "2" else {
            throw RigError.unsupportedOperation("TS-480 memory RX makes FT unavailable")
        }
        try await sendCommand("FT")
        let transmit = try ts480Selector(try await receiveResponse(), command: "FT")
        guard transmit != "2" else {
            throw RigError.unsupportedOperation("Memory transmit routing is not represented by the VFO API")
        }
        return (receive != transmit, transmit == "1" ? .b : .a)
    }

    func ts480SplitFlag() async throws -> Bool {
        try await sendCommand("IF")
        let reply = Array(try await receiveResponse())
        guard reply.count == 37, reply[0] == "I", reply[1] == "F",
              reply[28] == "0" || reply[28] == "1",
              reply[30] == "0" || reply[30] == "1" || reply[30] == "2",
              reply[32] == "0" || reply[32] == "1" else { throw RigError.invalidResponse }
        return reply[32] == "1"
    }

    private func ts480Selector(_ reply: String, command: String) throws -> Character {
        guard reply.count == 3, reply.hasPrefix(command), let code = reply.last,
              code == "0" || code == "1" || code == "2" else { throw RigError.invalidResponse }
        return code
    }
}
