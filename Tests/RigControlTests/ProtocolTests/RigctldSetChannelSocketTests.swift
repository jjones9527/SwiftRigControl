import Foundation
import Network
import Testing
@testable import RigControl

/// `H` over a real socket: the server reads one value line per field the
/// channel declares before it dispatches (rigctl_parse.c:1159).
@Suite(.serialized) struct RigctldSetChannelSocketTests {

    private func start(_ radio: RadioDefinition) async throws -> (RigControlServer, UInt16, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let server = RigControlServer(rigController: rig)
        let port = try await startOnFreePort(server)
        return (server, port, mock)
    }

    private func frame(_ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0x04, 0xE0] + body + [0xFD]) }
    private func reply(_ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, 0x04] + body + [0xFD]) }

    @Test func bodyLinesAreConsumedThenTheCommandRuns() async throws {
        let (server, port, mock) = try await start(.Icom.ic735())  // channel 5: FREQ MODE WIDTH
        defer { Task { await server.stop() } }
        await mock.setResponse(for: frame([0x08, 0x05]), response: reply([0xFB]))
        await mock.setResponse(for: frame([0x07, 0x00]), response: reply([0xFB]))
        let client = try await TestClient.connect(port: port)
        defer { client.close() }

        // All four lines in one write, then a following command that must not be swallowed.
        #expect(try await client.request("H 5\n14074000\nUSB\n2400") == "RPRT 0\n")
        #expect(try await client.request("T 0").contains("RPRT 0"))

        let writes = await mock.recordedWrites
        #expect(writes.first == frame([0x08, 0x05]))
        #expect(writes.contains(frame([0x05, 0x00, 0x40, 0x07, 0x14, 0x00])))
    }

    @Test func aVFONameIsRefusedWithoutReadingABody() async throws {
        let (server, port, mock) = try await start(.Icom.ic735())
        defer { Task { await server.stop() } }
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        // RIG_ECONF is -2 and no body follows, so the next line is a command again.
        #expect(try await client.request("H VFOA") == "RPRT -2\n")
        #expect(try await client.request("T 0").contains("RPRT 0"))
        // Only the PTT frame went out: nothing was selected or written for H.
        #expect(await mock.recordedWrites.allSatisfy { $0[4] == 0x1C })
    }

    /// Reads until the text received so far equals `expected` (or times out).
    private func receive(_ client: TestClient, _ expected: String) async throws -> String {
        var text = ""
        while text.count < expected.count, let chunk = try await client.readAvailable() {
            text += chunk
        }
        return text
    }

    // Prompts match `rigctld -m 1` at SHA=814b01163 (`+H 0` answers
    // "set_channel: 0\nBank Num: "), rigctl_parse.c:1237-1505.

    @Test func extendedModeSendsTheHeaderThenAPromptPerField() async throws {
        let (server, port, mock) = try await start(.Icom.ic735())
        defer { Task { await server.stop() } }
        await mock.setResponse(for: frame([0x08, 0x05]), response: reply([0xFB]))
        await mock.setResponse(for: frame([0x07, 0x00]), response: reply([0xFB]))
        let client = try await TestClient.connect(port: port)
        defer { client.close() }

        try await client.sendRaw("+H 5\n")
        #expect(try await receive(client, "set_channel: 5\nFrequency: ") == "set_channel: 5\nFrequency: ")
        try await client.sendRaw("14074000\n")
        #expect(try await receive(client, "mode (FM,LSB,etc...): ") == "mode (FM,LSB,etc...): ")
        try await client.sendRaw("USB\n")
        #expect(try await receive(client, "width: ") == "width: ")
        try await client.sendRaw("2400\n")
        #expect(try await receive(client, "RPRT 0\n") == "RPRT 0\n")
    }

    @Test func separatorEndsTheHeader() async throws {
        let (server, port, mock) = try await start(.Icom.ic735())
        defer { Task { await server.stop() } }
        await mock.setResponse(for: frame([0x08, 0x05]), response: reply([0xFB]))
        await mock.setResponse(for: frame([0x07, 0x00]), response: reply([0xFB]))
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        try await client.sendRaw(";H 5\n14074000 USB 2400\n")
        let expected = "set_channel: 5;Frequency: mode (FM,LSB,etc...): width: RPRT 0\n"
        #expect(try await receive(client, expected) == expected)
    }

    @Test func defaultModeHasNoPromptsAndValuesMayShareALine() async throws {
        let (server, port, mock) = try await start(.Icom.ic735())
        defer { Task { await server.stop() } }
        await mock.setResponse(for: frame([0x08, 0x05]), response: reply([0xFB]))
        await mock.setResponse(for: frame([0x07, 0x00]), response: reply([0xFB]))
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        #expect(try await client.request("H 5\n14074000 USB\n2400") == "RPRT 0\n")
    }

    @Test func textAfterTheLastValueRunsAsTheNextCommand() async throws {
        let (server, port, mock) = try await start(.Icom.ic735())
        defer { Task { await server.stop() } }
        await mock.setResponse(for: frame([0x08, 0x05]), response: reply([0xFB]))
        await mock.setResponse(for: frame([0x07, 0x00]), response: reply([0xFB]))
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        // rigctld's stream reader leaves "T 0" for the next command
        // (scanfc, rigctl_parse.c:657-685 at ba5c3640c); it was dropped before.
        try await client.sendRaw("H 5\n14074000 USB 2400 T 0\n")
        #expect(try await receive(client, "RPRT 0\nRPRT 0\n") == "RPRT 0\nRPRT 0\n")
        #expect(await mock.recordedWrites.last?[4] == 0x1C)
    }

    @Test func extendedTextAfterTheLastValueRunsAfterTheReply() async throws {
        let (server, port, mock) = try await start(.Icom.ic735())
        defer { Task { await server.stop() } }
        await mock.setResponse(for: frame([0x08, 0x05]), response: reply([0xFB]))
        await mock.setResponse(for: frame([0x07, 0x00]), response: reply([0xFB]))
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        try await client.sendRaw("+H 5\n14074000 USB 2400 +T 0\n")
        let expected = "set_channel: 5\nFrequency: mode (FM,LSB,etc...): width: RPRT 0\nset_ptt: 0\nRPRT 0\n"
        #expect(try await receive(client, expected) == expected)
    }

    @Test func extendedBadValueStopsPrompting() async throws {
        let (server, port, mock) = try await start(.Icom.ic735())
        defer { Task { await server.stop() } }
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        try await client.sendRaw("+H 5\n")
        #expect(try await receive(client, "set_channel: 5\nFrequency: ") == "set_channel: 5\nFrequency: ")
        try await client.sendRaw("abc\n")
        #expect(try await receive(client, "RPRT -1\n") == "RPRT -1\n")
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func extendedVFOTargetIsRefusedWithoutPrompts() async throws {
        let (server, port, _) = try await start(.Icom.ic735())
        defer { Task { await server.stop() } }
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        #expect(try await client.request("+H VFOA") == "set_channel: VFOA\nRPRT -2\n")
    }

    /// After a refused value rigctld reads what it did not consume as
    /// commands (`rigctld -m 1` at ba5c3640c: `H 0` + `1 1 fz f` answers
    /// RPRT -1 then the frequency). `%127s` has consumed the frequency word.
    @Test func textAfterARefusedFrequencyRunsAsTheNextCommand() async throws {
        let (server, port, mock) = try await start(.Icom.ic735())
        defer { Task { await server.stop() } }
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        try await client.sendRaw("H 5\nabc T 0\n")
        #expect(try await receive(client, "RPRT -1\nRPRT 0\n") == "RPRT -1\nRPRT 0\n")
        #expect(await mock.recordedWrites.map { $0[4] } == [0x1C])
    }

    /// `%ld` consumes nothing it cannot convert, so the refused word itself
    /// is the next command (`H 0` + `f` answers RPRT -1 then the frequency).
    @Test func aRefusedWidthIsReadAsTheNextCommand() async throws {
        let (server, port, mock) = try await start(.Icom.ic735())
        defer { Task { await server.stop() } }
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        try await client.sendRaw("H 5\n14074000 USB T 0\n")
        #expect(try await receive(client, "RPRT -1\nRPRT 0\n") == "RPRT -1\nRPRT 0\n")
        #expect(await mock.recordedWrites.map { $0[4] } == [0x1C])
    }

    @Test func aBadBodyValueIsInvalid() async throws {
        let (server, port, mock) = try await start(.Icom.ic735())
        defer { Task { await server.stop() } }
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        // The refusal ends the body, so "USB" and "2400" are then read as
        // commands (as rigctld does) and their replies may arrive in the same
        // read; only the first line is the answer to H.
        let reply = try await client.request("H 5\nabc\nUSB\n2400")
        #expect(reply.split(separator: "\n").first == "RPRT -1")
        #expect(await mock.recordedWrites.isEmpty)
    }
}
