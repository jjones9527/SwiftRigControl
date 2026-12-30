import Foundation
import Network
import Testing
@testable import RigControl

/// MacWinlink #841: the server ran its listener and every client connection on
/// the main dispatch queue, so while the host app's main thread was busy no
/// client was answered, not even an unkey. A client that keyed the radio could
/// then not be overridden. The server now has a queue of its own.
@Suite(.serialized) struct RigControlServerMainThreadTests {

    /// Holds the main thread for `seconds`, as a busy or stalled UI would.
    private func blockMainThread(for seconds: TimeInterval) async throws -> Task<Void, Never> {
        let task = Task.detached {
            await MainActor.run { Thread.sleep(forTimeInterval: seconds) }
        }
        try await Task.sleep(for: .milliseconds(300))
        return task
    }

    @Test func keyedClientHeldOpen_UnkeyFromAnotherClientWhileMainThreadIsBusy() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let server = RigControlServer(rigController: rig)
        let port = try await startOnFreePort(server)
        defer { Task { await server.stop() } }

        // Client A keys the radio and stays connected.
        let keyer = try await TestClient.connect(port: port)
        defer { keyer.close() }
        #expect(try await keyer.request("T 1").contains("RPRT 0"))
        #expect(try await rig.isPTTEnabled())

        let busy = try await blockMainThread(for: 4)
        // Client B, while the main thread is held: connects, reads PTT, unkeys.
        // `request` gives up after 2 s without a reply.
        let other = try await TestClient.connect(port: port)
        defer { other.close() }
        let read = try await other.request("+t")
        #expect(read.contains("PTT: 1"), "read while the main thread is busy: \(read)")
        let unkey = try await other.request("T 0")
        #expect(unkey.contains("RPRT 0"), "unkey while the main thread is busy: \(unkey)")
        #expect(try await rig.isPTTEnabled() == false)
        await busy.value
    }

    @Test func newClientIsAdmittedWhileMainThreadIsBusy() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let server = RigControlServer(rigController: rig)
        let port = try await startOnFreePort(server)
        defer { Task { await server.stop() } }

        let busy = try await blockMainThread(for: 4)
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        #expect(try await client.request("T 0").contains("RPRT 0"))
        await busy.value
    }

    @Test func reportsClientsAndKeying() async throws {
        final class Events: @unchecked Sendable {
            private let lock = NSLock()
            private var list: [RigControlServerEvent] = []
            func append(_ event: RigControlServerEvent) { lock.withLock { list.append(event) } }
            var all: [RigControlServerEvent] { lock.withLock { list } }
        }
        let events = Events()
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let server = RigControlServer(rigController: rig, eventHandler: { events.append($0) })
        let port = try await startOnFreePort(server)
        defer { Task { await server.stop() } }

        let client = try await TestClient.connect(port: port)
        #expect(try await client.request("T 1").contains("RPRT 0"))
        #expect(try await client.request("T 0").contains("RPRT 0"))
        client.close()
        for _ in 0..<40 where !events.all.contains(.clientDisconnected(client: 1)) {
            try await Task.sleep(for: .milliseconds(50))
        }

        let all = events.all
        guard case .clientConnected(client: 1, _) = all.first else {
            Issue.record("first event: \(String(describing: all.first))")
            return
        }
        let keying = all.compactMap { event -> String? in
            guard case .ptt(let client, let enabled, let reply, _) = event else { return nil }
            return "\(client) \(enabled) \(reply)"
        }
        #expect(keying == ["1 true RPRT 0", "1 false RPRT 0"])
        #expect(all.last == .clientDisconnected(client: 1))
    }
}
