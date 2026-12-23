import Foundation

// MARK: - rigctld `w` / `W` on the radio
//
// Deliberate divergence: Hamlib rigctld exposes send_cmd to every client and
// no option turns it off (test_list, rigctl_parse.c:434-435 at 814b01163, and
// doc/man1/rigctld.1:1678-1700). The bridge refuses it (RPRT -11, RIG_ENAVAIL,
// as for any command it does not offer) unless the app opts in with
// ``RigControlServer/allowsRawCommands``: raw bytes can key the transmitter
// without the library's PTT tracking seeing it, and the listener binds every
// interface by default.
//
// The bytes go out inside the protocol's own transaction gate, so they do
// not split a frame of the library's own polling. Afterwards the state
// cache is cleared, since the raw command may have changed anything.

extension RigctldCommandHandler {

    /// Read timeout for each wait on a raw reply. Hamlib uses the port's
    /// timeout; SwiftRigControl's protocols wait 1 s for a reply.
    static let rawReplyTimeout: TimeInterval = 1.0

    func sendRawCommand(_ command: RigctldCommand) async -> RigctldResponse {
        guard case .sendCommand(let text, let reply) = command else {
            return .error(.internalError, command: command)
        }
        guard allowsRawCommands else { return .error(.notSupported, command: command) }

        let proto = await rigController.rawProtocol
        let gated = proto as? any GatedCATProtocol
        let family: RawCommandFamily
        if proto is DummyCATProtocol {
            family = .simulated   // Hamlib's dummy echoes (rigctl_parse.c:6098-6100)
        } else if let gated {
            family = await gated.rawCommandFamily
        } else {
            return .error(.notSupported, command: command)
        }

        let prepared: RigctldRawCommand
        do {
            prepared = try RigctldRawCommand(command: text, reply: reply, family: family)
        } catch {
            return .error(.invalidParam, command: command)
        }

        let result: (text: String, code: RigctldProtocol.ReturnCode)
        if family == .simulated {
            result = await prepared.collectReply(family: family, reader: SilentRawReader())
        } else if let gated {
            do {
                result = try await gated.withRawTransaction { transport in
                    try? await transport.flush()
                    try await transport.write(Data(prepared.bytes))
                    let reader = TransportRawReader(transport: transport, timeout: Self.rawReplyTimeout)
                    let collected = await prepared.collectReply(family: family, reader: reader)
                    try? await transport.flush()   // rig_flush_force
                    return collected
                }
            } catch RigError.timeout {
                // A failed write returns before `Reply: ` is printed.
                return .error(.timeout, command: command)
            } catch {
                return .error(.ioError, command: command)
            }
            await rigController.invalidateCache()
        } else {
            return .error(.notSupported, command: command)
        }

        var response = RigctldResponse(error: result.code, command: command)
        response.rawReply = result.text
        return response
    }
}

/// The dummy rig is never read.
private struct SilentRawReader: RigctldRawReader {
    func readString(max: Int, stopset: [UInt8]) async -> RigctldRawRead { .timeout }
}

/// `read_string` over a ``SerialTransport``. Bytes read past a stop byte are
/// kept for the next read of the same command, as they stay in the port for
/// Hamlib, and dropped with the port flush at the end.
private actor TransportRawReader: RigctldRawReader {
    private let transport: any SerialTransport
    private let timeout: TimeInterval
    private var pending: [UInt8] = []

    init(transport: any SerialTransport, timeout: TimeInterval) {
        self.transport = transport
        self.timeout = timeout
    }

    func readString(max: Int, stopset: [UInt8]) async -> RigctldRawRead {
        var bytes: [UInt8] = []
        guard max >= 1 else { return .bytes([]) }
        while bytes.count < max - 1 {
            if pending.isEmpty {
                do {
                    pending = Array(try await transport.read(timeout: timeout))
                } catch RigError.timeout {
                    return .timeout
                } catch {
                    return .failure(.ioError)
                }
                if pending.isEmpty { return .timeout }
            }
            let byte = pending.removeFirst()
            bytes.append(byte)
            if stopset.contains(byte) { break }
        }
        return .bytes(bytes)
    }
}
