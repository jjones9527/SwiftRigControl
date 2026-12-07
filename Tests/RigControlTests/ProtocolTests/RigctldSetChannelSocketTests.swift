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

    @Test func aBadBodyValueIsInvalid() async throws {
        let (server, port, mock) = try await start(.Icom.ic735())
        defer { Task { await server.stop() } }
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        #expect(try await client.request("H 5\nabc\nUSB\n2400") == "RPRT -1\n")
        #expect(await mock.recordedWrites.isEmpty)
    }
}
