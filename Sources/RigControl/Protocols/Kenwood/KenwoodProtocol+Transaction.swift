import Foundation

extension KenwoodProtocol {
    // Acquire once at public/API bridge boundaries. Compound commands call
    // InTransaction helpers to retain ownership without recursive acquisition.
    func withCATTransaction<T: Sendable>(
        _ operation: () async throws -> T
    ) async throws -> T {
        await transactionGate.acquire()
        do {
            try CATTransactionGate.checkCancellation()
            await discardStaleInput()
            let result = try await CATTransactionGate.runToCompletion(operation)
            await transactionGate.release()
            return result
        } catch {
            await transactionGate.release()
            throw error
        }
    }

    /// Discards input left on the port before an operation writes.
    ///
    /// A reply that arrives after its command timed out (a busy radio, or a
    /// Mac too loaded to read it in time) would otherwise be read as the reply
    /// to the next command: a stale `FA` as the current frequency, or an `ID`
    /// as an answer to `FA`. Hamlib flushes before every command it writes
    /// (`rig_flush` in `kenwood_transaction`, kenwood.c:400-401 at ba5c3640c)
    /// but not before the `ID;` that verifies a set (kenwood.c:459-460).
    /// Within one operation our reads already skip or reject replies they do
    /// not expect, and some write two commands before reading (`RM` then
    /// `ID` for the TX meters), so the flush is once per operation. A reply
    /// still on its way when the flush runs is read past by
    /// ``receiveResponse()`` (`KenwoodReplyMatching.swift`). Before connect
    /// the port is closed; ``connectInTransaction()`` flushes after opening
    /// it. Flush errors are ignored, as Hamlib ignores them.
    private func discardStaleInput() async {
        guard await transport.isOpen else { return }
        try? await transport.flush()
    }

    // MARK: - Wire I/O

    /// Sends a command to the radio, and records the prefix its reply must
    /// carry for ``receiveResponse()``.
    func sendCommand(_ command: String) async throws {
        var data = command.data(using: .ascii) ?? Data()
        data.append(KenwoodProtocol.terminator)
        expectReply(to: command)
        try await transport.write(data)
    }

    /// Receives the reply to the last command sent, reading past replies with
    /// another prefix as Hamlib does (`KenwoodReplyMatching.swift`).
    ///
    /// - Returns: The reply without its `;`, or an error reply (`?`, `N`,
    ///   `E`, `O`) for the caller to map.
    /// - Throws: `RigError.invalidResponse` when ``wrongReplyRereads`` + 1
    ///   replies in a row had the wrong prefix; `RigError.timeout` when the
    ///   radio does not answer.
    func receiveResponse() async throws -> String {
        try await readMatchingReply()
    }

    /// Reads one reply, unchecked: for loops that skip unrelated frames with
    /// their own budget.
    func readReplyFrame() async throws -> String {
        let data = try await transport.readUntil(
            terminator: KenwoodProtocol.terminator,
            timeout: responseTimeout
        )

        var responseData = data
        if responseData.last == KenwoodProtocol.terminator {
            responseData.removeLast()
        }

        guard let response = String(data: responseData, encoding: .ascii) else {
            throw RigError.invalidResponse
        }

        return response
    }

    /// Sends a set command and confirms the radio accepted it.
    ///
    /// Kenwood set commands produce no reply, so waiting for one only
    /// times out. Like Hamlib `kenwood_transaction`
    /// (`kenwood.c:427-443`), each set is followed by `ID;`, which
    /// always answers. If the radio rejects the set command, its `?;`,
    /// `N;`, `E;` or `O;` arrives before the `ID` reply
    /// (`kenwood.c:518-600`). Unsolicited replies such as `FA` / `FB`
    /// auto-information are skipped, as Hamlib does at
    /// `kenwood.c:691-696`.
    ///
    /// - Parameter command: The set command, without the `;`
    ///   terminator.
    /// - Throws: `RigError.commandFailed` for `?;`,
    ///   `RigError.unsupportedOperation` for `N;`,
    ///   `RigError.serialPortError` for `E;`,
    ///   `RigError.invalidResponse` for `O;` or when no `ID` reply
    ///   arrives within ``verifyReplySkipBudget`` replies, and
    ///   `RigError.timeout` if the radio does not answer at all.
    func sendSetCommand(_ command: String) async throws {
        try await sendCommand(command)
        try await sendCommand("ID")
        // This loop is kenwood.c's verify path (721-770), not the query
        // prefix check; it reads past unrelated frames with its own budget.
        expectedReplyPrefix = nil

        for _ in 0..<Self.verifyReplySkipBudget {
            let reply = try await readReplyFrame()
            if reply.hasPrefix("ID") {
                return
            }

            let failure: RigError
            switch reply {
            case "?":
                failure = .commandFailed("Radio rejected \(command);")
            case "N":
                failure = .unsupportedOperation("Radio does not support \(command);")
            case "E":
                failure = .serialPortError("Radio reported a communication error for \(command);")
            case "O":
                failure = .invalidResponse
            default:
                // Unsolicited auto-information; keep reading.
                continue
            }

            // The radio still answers the ID; that followed the
            // rejected command. Consume it so the next transaction
            // starts clean.
            _ = try? await readReplyFrame()
            throw failure
        }

        throw RigError.invalidResponse
    }
}

extension KenwoodProtocol: KenwoodReplyMatching {}
