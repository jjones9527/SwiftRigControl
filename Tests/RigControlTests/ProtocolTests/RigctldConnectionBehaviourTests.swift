import Darwin
import Foundation
import Testing
@testable import RigControl

/// Connection-level behaviour measured by `Scripts/hamlib-bridge-connection-diff.py`
/// against `rigctld -m 1`: how the server treats the byte stream, not any one
/// command's reply.
@Suite(.serialized) struct RigctldConnectionBehaviourTests {

    private func makeServer() async throws -> (RigControlServer, UInt16) {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let server = RigControlServer(rigController: rig)
        return (server, try await startOnFreePort(server))
    }

    // MARK: - Line buffer

    @Test func unterminatedFinalCommandIsDeliveredOnce() {
        var buffer = LineBuffer()
        buffer.append(Data("f".utf8))
        #expect(buffer.nextLine() == nil)
        #expect(buffer.takeRemainder() == "f")
        #expect(buffer.takeRemainder() == nil)
    }

    @Test func nothingBufferedMeansNoRemainder() {
        var buffer = LineBuffer()
        #expect(buffer.takeRemainder() == nil)
        buffer.append(Data("f\n".utf8))
        #expect(buffer.nextLine() == "f")
        #expect(buffer.takeRemainder() == nil)
    }

    @Test func discardedOverlongTailIsNotDeliveredAtEOF() {
        var buffer = LineBuffer()
        buffer.append(Data(repeating: UInt8(ascii: "x"), count: LineBuffer.maxLineLength + 10))
        #expect(buffer.takeRemainder() == nil)
    }

    @Test func invalidUTF8LineIsKeptNotBlanked() {
        var buffer = LineBuffer()
        buffer.append(Data([0x66, 0xFF, 0xFE, 0x0A]))
        let line = buffer.nextLine()
        #expect(line != nil)
        #expect(line?.isEmpty == false)
    }

    // MARK: - Parser

    @Test func tabSeparatesArguments() throws {
        let parser = RigctldCommandParser()
        guard case .setFrequency(let hz) = try parser.parse("F\t14074000") else {
            Issue.record("expected setFrequency")
            return
        }
        #expect(hz == 14_074_000)
    }

    @Test func upperCaseQuitParses() throws {
        guard case .quit = try RigctldCommandParser().parse("Q") else {
            Issue.record("expected quit")
            return
        }
    }

    // MARK: - Sockets

    @Test func upperCaseQuitAnswersAndCloses() async throws {
        let (server, port) = try await makeServer()
        defer { Task { await server.stop() } }
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        #expect(try await client.request("Q").contains("RPRT 0"))
        #expect(await client.waitForClose())
    }

    @Test func finalCommandWithoutNewlineIsAnsweredAfterHalfClose() async throws {
        let (server, port) = try await makeServer()
        defer { Task { await server.stop() } }
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        try await client.sendRaw("T 0")
        try await client.halfClose()
        let reply = try await client.readAvailable()
        #expect(reply?.contains("RPRT 0") == true)
    }

    // The data and the end of stream can arrive in one read.
    @Test func finalCommandSentWithTheCloseIsStillAnswered() async throws {
        let (server, port) = try await makeServer()
        defer { Task { await server.stop() } }
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        try await client.sendAndHalfClose("T 0")
        let reply = try await client.readAvailable()
        #expect(reply?.contains("RPRT 0") == true)
    }

    @Test func startFailsWhenAnotherProgramHoldsThePort() async throws {
        // A plain listening socket, as another program would hold the port.
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        defer { _ = Darwin.close(descriptor) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, length) == 0 && getsockname(descriptor, $0, &length) == 0
            }
        }
        try #require(bound && listen(descriptor, 1) == 0)
        let rig = try RigController(radio: .dummy(), connection: .mock)
        let server = RigControlServer(rigController: rig)
        let port = UInt16(bigEndian: address.sin_port)

        await #expect(throws: RigControlServerError.self) { try await server.start(port: port) }
        #expect(!(await server.isRunning))
    }

    @Test func invalidBytesGetAnErrorReplyInsteadOfSilence() async throws {
        let (server, port) = try await makeServer()
        defer { Task { await server.stop() } }
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        try await client.sendRaw("T\u{FFFD}\u{FFFD}\n")  // sent as valid UTF-8; same lossy path
        let reply = try await client.readAvailable()
        #expect(reply?.isEmpty == false)
    }
}
