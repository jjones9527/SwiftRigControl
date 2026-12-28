import Foundation
import Testing
@testable import RigControl

/// The Elecraft connect / disconnect handshake: the `AI` and `K2` values
/// saved at connect and restored at close (`elecraft_open` /
/// `elecraft_close`, `rigs/kenwood/elecraft.c:170-190`, `380-393`,
/// `407-434` at Hamlib ba5c3640c).
@Suite struct ElecraftHandshakeTests {

    private static func ascii(_ text: String) -> Data { Data(text.utf8) }

    private func make(_ radio: RadioDefinition) throws -> (ElecraftProtocol, MockTransport) {
        let mock = MockTransport()
        let rig = try #require(radio.createProtocol(transport: mock) as? ElecraftProtocol)
        return (rig, mock)
    }

    private func writes(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: - K2 (AI bytes hardware-verified; K2 / K20 mock-tested)

    /// The exact K2 operations at connect and close: flush, `AI;`, `AI0;`
    /// (hardware-verified), then `K2;` and `K20;`, the level save and the
    /// basic mode `k2_open` ends at (`elecraft.c:170-181`,
    /// `k2.c:681-712`). Close restores the level, then `AI`, in
    /// `elecraft_close`'s order (`elecraft.c:411-431`). No `K22;` filter
    /// probe and no `ID;` verification.
    @Test func k2ConnectSavesAndCloseRestoresTheExtensionLevel() async throws {
        let (k2, mock) = try make(.Elecraft.k2)
        await mock.setResponse(for: Self.ascii("AI;"), response: Self.ascii("AI1;"))
        await mock.setResponse(for: Self.ascii("K2;"), response: Self.ascii("K21;"))
        try await k2.connect()
        await k2.disconnect()
        #expect(await mock.recordedOperations == [
            .flush,
            .write(Self.ascii("AI;")),
            .write(Self.ascii("AI0;")),
            .write(Self.ascii("K2;")),
            .write(Self.ascii("K20;")),
            .write(Self.ascii("K21;")),
            .write(Self.ascii("AI1;")),
        ])
    }

    /// A K2 at `K22` is put back at `K22`, after the session's `m` left
    /// it at `K20` (the ROADMAP item this closes).
    @Test func k2RestoresK22AfterAPassbandRead() async throws {
        let (k2, radio) = try makeScripted(.Elecraft.k2)
        await radio.setReplies(["AI;": "AI0;", "K2;": "K22;", "FW;": "FW160020;"])
        try await k2.connect()
        _ = try await k2.readPassband(vfo: .a)
        await k2.disconnect()
        #expect(await radio.writes == [
            "AI;", "AI0;", "K2;", "K20;", "K22;", "FW;", "K20;", "K22;", "AI0;",
        ])
    }

    /// Without `AI` or `K2` replies the K2 connects and restores nothing;
    /// `K20;` isn't sent when the level wasn't read.
    @Test func k2WithoutRepliesRestoresNothing() async throws {
        let (k2, mock) = try make(.Elecraft.k2)
        try await k2.connect()
        await k2.disconnect()
        #expect(await mock.recordedOperations == [
            .flush,
            .write(Self.ascii("AI;")),
            .write(Self.ascii("AI0;")),
            .write(Self.ascii("K2;")),
        ])
    }

    /// A malformed `K2;` reply is ignored the same way.
    @Test(arguments: ["K24;", "K2x;", "?;"])
    func k2IgnoresAMalformedExtensionLevel(reply: String) async throws {
        let (k2, radio) = try makeScripted(.Elecraft.k2)
        await radio.setReplies(["AI;": "AI1;", "K2;": reply])
        try await k2.connect()
        await k2.disconnect()
        #expect(await radio.writes == ["AI;", "AI0;", "K2;", "AI1;"])
    }

    // MARK: - K3 family: K22 only after a parsed K2 reply

    private func makeScripted(_ radio: RadioDefinition) throws -> (ElecraftProtocol, ScriptedElecraftTransport) {
        let transport = ScriptedElecraftTransport()
        let rig = try #require(radio.createProtocol(transport: transport) as? ElecraftProtocol)
        return (rig, transport)
    }

    /// The happy path: `AI0;` is verified with `ID;` (`kenwood_set_trn`,
    /// `kenwood.c:5938`, then `kenwood.c:451-474`), `K22;` isn't
    /// (`kenwood.c:433`), and both restores are verified.
    @Test func k3ConnectAndCloseBytes() async throws {
        let (k3, radio) = try makeScripted(.Elecraft.k3)
        await radio.setReplies(["AI;": "AI2;", "K2;": "K20;"])
        try await k3.connect()
        await k3.disconnect()
        #expect(await radio.writes == [
            "AI;", "AI0;", "ID;", "K2;", "K22;",
            "K20;", "ID;", "AI2;", "ID;",
        ])
    }

    /// No answer to `K2;`: no `K22;`, and the connect fails as Hamlib's open
    /// does (`elecraft.c:174-181`). The `AI` mode changed so far is put back
    /// and the port is closed.
    @Test(arguments: [RadioDefinition.Elecraft.k3, .Elecraft.k3S, .Elecraft.kx2, .Elecraft.kx3])
    func noK2ReplyFailsTheConnectWithoutK22(_ definition: RadioDefinition) async throws {
        let (rig, radio) = try makeScripted(definition)
        await radio.setReplies(["AI;": "AI2;"])
        await #expect(throws: RigError.timeout) { try await rig.connect() }
        #expect(await radio.writes == ["AI;", "AI0;", "ID;", "K2;", "AI2;", "ID;"])
        #expect(await !radio.isOpen)
    }

    /// A `K2;` reply that isn't `K20` to `K23` fails the same way.
    @Test(arguments: ["K2;", "K24;", "K2x;", "K210;", "?;", "FA00014074000;"])
    func malformedK2ReplyFailsTheConnectWithoutK22(reply: String) async throws {
        let (k3, radio) = try makeScripted(.Elecraft.k3)
        await radio.setReplies(["AI;": "AI1;", "K2;": reply])
        do {
            try await k3.connect()
            Issue.record("connect succeeded with K2 reply \(reply)")
        } catch RigError.commandFailed {
        } catch RigError.timeout where reply == "FA00014074000;" {
            // A reply with another prefix is read past, as kenwood_transaction
            // does (kenwood.c:680-707); nothing else comes, so the read times out.
        } catch {
            Issue.record("unexpected error \(error) for \(reply)")
        }
        #expect(await radio.writes == ["AI;", "AI0;", "ID;", "K2;", "AI1;", "ID;"])
        #expect(await !radio.isOpen)
    }

    /// A `K2n;` that arrives after the connect gave up is not read as a
    /// later reply: the port is closed and the next connect flushes it.
    @Test func lateK2ReplyIsFlushedByTheNextConnect() async throws {
        let (k3, radio) = try makeScripted(.Elecraft.k3)
        await radio.setReplies(["AI;": "AI2;"])
        await #expect(throws: RigError.timeout) { try await k3.connect() }
        await radio.deliverLate("K21;")
        await radio.setReplies(["AI;": "AI2;", "K2;": "K23;"])
        try await k3.connect()
        await radio.clearWrites()
        await k3.disconnect()
        #expect(await radio.writes == ["K23;", "ID;", "AI2;", "ID;"])
    }

    // MARK: - Reconnect keeps the operator's settings

    /// The health monitor reconnects by disconnect then connect. When the
    /// restore at that disconnect fails (radio silent), the next connect
    /// reads our own `K22` / `AI0`; the operator's `K20` / `AI2` must still
    /// be what the final close restores.
    @Test func reconnectAfterFailedRestoreKeepsTheOriginals() async throws {
        let (k3, radio) = try makeScripted(.Elecraft.k3)
        await radio.setReplies(["AI;": "AI2;", "K2;": "K20;"])
        try await k3.connect()

        await radio.setAnswering(false)
        await k3.disconnect()
        #expect(await radio.writes.suffix(4) == ["K20;", "ID;", "AI2;", "ID;"])

        await radio.setAnswering(true)
        await radio.setReplies(["AI;": "AI0;", "K2;": "K22;"])
        try await k3.connect()
        await radio.clearWrites()
        await k3.disconnect()
        #expect(await radio.writes == ["K20;", "ID;", "AI2;", "ID;"])

        // That restore worked, so the next connect captures afresh.
        await radio.setReplies(["AI;": "AI1;", "K2;": "K21;"])
        try await k3.connect()
        await radio.clearWrites()
        await k3.disconnect()
        #expect(await radio.writes == ["K21;", "ID;", "AI1;", "ID;"])
    }

    /// A restore the radio rejects is kept too; the one it accepts is cleared.
    @Test func rejectedRestoreIsKeptAndAcceptedOneCleared() async throws {
        let (k3, radio) = try makeScripted(.Elecraft.k3)
        await radio.setReplies(["AI;": "AI2;", "K2;": "K21;"])
        try await k3.connect()
        await radio.setReplies(["K21;": "?;"])
        await k3.disconnect()

        await radio.setReplies(["AI;": "AI0;", "K2;": "K22;"])
        try await k3.connect()
        await radio.clearWrites()
        await k3.disconnect()
        // K21 was rejected and is restored again; AI2 went through the
        // first time, so this connect's AI0 was captured as the original.
        #expect(await radio.writes == ["K21;", "ID;", "AI0;", "ID;"])
    }

    /// The K2's restore is a plain write, so a closed port is the only
    /// failure it can see; the saved `AI` survives that.
    @Test func k2KeepsTheAutoInfoModeWhenThePortIsClosedAtDisconnect() async throws {
        let (k2, radio) = try makeScripted(.Elecraft.k2)
        await radio.setReplies(["AI;": "AI1;"])
        try await k2.connect()
        await radio.close()
        await k2.disconnect()
        await radio.setReplies(["AI;": "AI0;"])
        try await k2.connect()
        await radio.clearWrites()
        await k2.disconnect()
        #expect(await radio.writes == ["AI1;"])
    }
}

/// A text-CAT radio that answers from a queue: each write may queue a
/// scripted reply, reads take from the queue and time out when it's empty,
/// and `flush()` empties it. Unlike `MockTransport`, a reply that isn't
/// read stays queued, so late replies can be modelled.
private actor ScriptedElecraftTransport: SerialTransport {
    private var replies: [String: String] = ["ID;": "ID017;"]
    private var inbound: [String] = []
    private var answering = true
    private var portOpen = false
    private(set) var writes: [String] = []

    var isOpen: Bool { portOpen }

    func setReplies(_ table: [String: String]) {
        replies = table.merging(["ID;": "ID017;"]) { new, _ in new }
    }
    func setAnswering(_ value: Bool) { answering = value }
    func deliverLate(_ reply: String) { inbound.append(reply) }
    func clearWrites() { writes.removeAll() }

    func open() async throws { portOpen = true }
    func close() async { portOpen = false }
    func flush() async throws { inbound.removeAll() }

    func write(_ data: Data) async throws {
        guard portOpen else { throw RigError.notConnected }
        let text = String(decoding: data, as: UTF8.self)
        writes.append(text)
        if answering, let reply = replies[text] { inbound.append(reply) }
    }

    func read(timeout: TimeInterval) async throws -> Data {
        guard portOpen else { throw RigError.notConnected }
        guard !inbound.isEmpty else { throw RigError.timeout }
        return Data(inbound.removeFirst().utf8)
    }

    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        try await read(timeout: timeout)
    }

    func setDTR(_ enabled: Bool) async throws {}
    func setRTS(_ enabled: Bool) async throws {}
}
