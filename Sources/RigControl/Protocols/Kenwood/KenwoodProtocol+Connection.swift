import Foundation

// MARK: - Connection: `ID` and `AI` at connect, `AI` restore at disconnect
//
// The policy per radio and Hamlib's open and close are described in
// `KenwoodAutoInformation.swift`. Connect sends `ID`; on a reply naming the
// radio it reads `AI` (if the backend does), sends `AI0` (verified with `ID`)
// unless the read answered off, and keeps the state for disconnect where the
// backend's close restores it.
//
// Divergences, all keeping a connect that succeeds (as before v1.7.0):
//   - No `ID` answer: nothing more is sent. Hamlib retries `ID` after 200 ms,
//     then tries `FA`, and fails the open if that is not answered either
//     (kenwood.c:1541-1548, 1631-1652).
//   - An `ID` reply for another model (or `?`): we still send `AI0`, as every
//     connect did before; Hamlib leaves `AI` alone (wrong model) or fails the
//     open (`?`). The same for radios whose backend model is not in Hamlib's
//     ID table (TX-500, SDR Console, QCX/QDX): Hamlib's own comment says it
//     "cannot cope with AI mode", and its skip there comes from the table, not
//     from the radio. Upstream made the same call for the QMX, which answers a
//     TS-480 `ID`: `qrplabs_qmx_open` sends `AI0` itself (qmx.c:477-481).
//   - Unsolicited replies before the `ID` or `AI` reply are skipped, as
//     ``sendSetCommand(_:)`` skips them; Hamlib opens with no retries and
//     would fail the read.
//   - `PS`, `FV` and `IF` are not read (see the file comment there).

extension KenwoodProtocol {

    public func connect() async throws {
        try await withCATTransaction {
            try await connectInTransaction()
        }
    }

    func connectInTransaction() async throws {
        powerSDRSWR = 0
        try await transport.open()
        try await transport.flush()
        await openAutoInformation()
    }

    /// Writes back the `AI` state read at connect where the Hamlib backend's
    /// close does (`kenwood_close`), then closes the port.
    public func disconnect() async {
        await transactionGate.acquire()
        await closeAutoInformation()
        await transport.close()
        await transactionGate.release()
    }

    /// Runs the connect-time `ID` / `AI` exchange. Errors are ignored, as
    /// Hamlib ignores the `AI` ones.
    func openAutoInformation() async {
        identityAtConnect = nil
        autoInformationToRestore = nil
        let policy = autoInformation

        guard policy.identity != .notProbed else {
            // The public initializer (and the QMX adapter built on it): the
            // unverified `AI0` every connect sent through v1.6.0.
            try? await sendCommand("AI0")
            return
        }
        guard let identity = await readIdentity() else {
            identityAtConnect = .noAnswer
            return
        }
        identityAtConnect = identity

        guard policy.matches(identity) else {
            if policy.turnOff != .never { try? await sendSetCommand("AI0") }
            return
        }

        let state = policy.readsState ? await readAutoInformationState() : nil
        switch policy.turnOff {
        case .always:
            try? await sendSetCommand("AI0")
        case .unlessReadOff:
            if state != false { try? await sendSetCommand("AI0") }
        case .never:
            break
        }
        if let onCommand = policy.restoreOnCommand, let state {
            autoInformationToRestore = state ? onCommand : "AI0"
        }
    }

    /// Writes back the state read at connect, once (`kenwood_close` ignores
    /// errors).
    func closeAutoInformation() async {
        guard let command = autoInformationToRestore else { return }
        autoInformationToRestore = nil
        try? await sendSetCommand(command)
    }

    /// Sends `ID` and returns the outcome, or nil when the radio did not
    /// answer.
    func readIdentity() async -> KenwoodIdentityProbe? {
        do {
            try await sendCommand("ID")
            for _ in 0..<Self.verifyReplySkipBudget {
                let reply = try await receiveResponse()
                if reply.hasPrefix("ID") || ["?", "N", "E", "O"].contains(reply) {
                    return KenwoodIdentityProbe.parse(reply)
                }
            }
            return nil
        } catch {
            return nil
        }
    }

    /// Reads `AI` (`kenwood_get_trn`): true for on, false for `AI0`, nil for
    /// no answer or a reply that is not 3 characters.
    func readAutoInformationState() async -> Bool? {
        do {
            try await sendCommand("AI")
            for _ in 0..<Self.verifyReplySkipBudget {
                let reply = try await receiveResponse()
                if reply.hasPrefix("AI") {
                    return KenwoodAutoInformation.state(fromHFReply: reply)
                }
                if ["?", "N", "E", "O"].contains(reply) { return nil }
            }
            return nil
        } catch {
            return nil
        }
    }
}
