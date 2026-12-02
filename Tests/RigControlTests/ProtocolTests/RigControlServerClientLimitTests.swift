import Foundation
import Network
import Testing
@testable import RigControl

/// Locks the rigctld client cap ported from Hamlib `2870074`: connections
/// past `maxClients` are closed at once, admitted clients keep working,
/// and a slot frees up when a client leaves.
@Suite(.serialized) struct RigControlServerClientLimitTests {

    @Test func defaultMatchesHamlibRigctld() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        let server = RigControlServer(rigController: rig)
        #expect(server.maxClients == 32)
        #expect(RigControlServer.defaultMaxClients == 32)
    }

    @Test func connectionPastLimitIsClosedAndSlotIsReleased() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let server = RigControlServer(rigController: rig, maxClients: 1)
        let port = try await startOnFreePort(server)
        defer { Task { await server.stop() } }

        let first = try await TestClient.connect(port: port)
        #expect(try await first.request("T 0").contains("RPRT 0"))

        // Over the limit: the server closes the connection unanswered.
        let second = try await TestClient.connect(port: port)
        #expect(await second.waitForClose())
        second.close()

        // The admitted client is not disturbed.
        #expect(try await first.request("T 0").contains("RPRT 0"))

        // Once it leaves, the slot is free again.
        first.close()
        var admitted = false
        for _ in 0..<20 where !admitted {
            try await Task.sleep(for: .milliseconds(50))
            let third = try await TestClient.connect(port: port)
            admitted = (try? await third.request("T 0").contains("RPRT 0")) ?? false
            third.close()
        }
        #expect(admitted)
    }

    @Test func commandsFromDifferentClientsDoNotInterleave() async throws {
        let caps = RigCapabilities()
        let radio = RadioDefinition(manufacturer: .dummy, model: "Blocking test", defaultBaudRate: 9600,
                                    capabilities: caps, protocolFactory: { BlockingCAT(transport: $0) })
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? BlockingCAT)
        let server = RigControlServer(rigController: rig)
        let port = try await startOnFreePort(server)
        let first = try await TestClient.connect(port: port)
        let second = try await TestClient.connect(port: port)
        defer { first.close(); second.close(); Task { await server.stop() } }

        let setTask = Task { try await first.request("F 14000000") }
        await proto.waitUntilSetStarts()
        // `+f` (extended) always ends with RPRT; a plain getter prints only its value.
        let getTask = Task { try await second.request("+f") }
        try await Task.sleep(for: .milliseconds(100))
        #expect(await proto.events == ["set started"])
        await proto.finishSet()
        #expect(try await setTask.value.contains("RPRT 0"))
        #expect(try await getTask.value.contains("RPRT 0"))
        #expect(await proto.events == ["set started", "set finished", "get"])
    }

    @Test func separateHandlersShareControllerQueue() async throws {
        let caps = RigCapabilities()
        let radio = RadioDefinition(manufacturer: .dummy, model: "Blocking test", defaultBaudRate: 9600,
                                    capabilities: caps, protocolFactory: { BlockingCAT(transport: $0) })
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? BlockingCAT)
        let first = RigctldCommandHandler(rigController: rig)
        let second = RigctldCommandHandler(rigController: rig)
        let setTask = Task { await first.handle(.setFrequency(hz: 14_000_000)) }
        await proto.waitUntilSetStarts()
        let getTask = Task { await second.handle(.getFrequency) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(await proto.events == ["set started"])
        await proto.finishSet()
        #expect(await setTask.value.returnCode == .ok)
        #expect(await getTask.value.returnCode == .ok)
        #expect(await proto.events == ["set started", "set finished", "get"])
    }

    @Test func cancelledQueuedCommandDoesNotReachRadio() async throws {
        let caps = RigCapabilities()
        let radio = RadioDefinition(manufacturer: .dummy, model: "Blocking test", defaultBaudRate: 9600,
                                    capabilities: caps, protocolFactory: { BlockingCAT(transport: $0) })
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? BlockingCAT)
        let handler = RigctldCommandHandler(rigController: rig)
        let setTask = Task { await handler.handle(.setFrequency(hz: 14_000_000)) }
        await proto.waitUntilSetStarts()
        let cancelled = Task { await handler.handle(.getFrequency) }
        for _ in 0..<100 {
            if await rig.rigctldCommandWaiters.count == 1 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await rig.rigctldCommandWaiters.count == 1)
        cancelled.cancel()
        await proto.finishSet()
        #expect(await setTask.value.returnCode == .ok)
        #expect(await cancelled.value.returnCode != .ok)
        #expect(await handler.handle(.getFrequency).returnCode == .ok)
        #expect(await proto.events == ["set started", "set finished", "get"])
    }
}

private actor BlockingCAT: CATProtocol {
    let transport: any SerialTransport
    let capabilities = RigCapabilities()
    private(set) var events: [String] = []
    private var startedWaiter: CheckedContinuation<Void, Never>?
    private var finishWaiter: CheckedContinuation<Void, Never>?

    init(transport: any SerialTransport) { self.transport = transport }
    func connect() async throws {}
    func disconnect() async {}
    func setFrequency(_ hz: UInt64, vfo: VFO) async throws {
        events.append("set started")
        startedWaiter?.resume()
        startedWaiter = nil
        await withCheckedContinuation { finishWaiter = $0 }
        events.append("set finished")
    }
    func waitUntilSetStarts() async {
        if events.contains("set started") { return }
        await withCheckedContinuation { startedWaiter = $0 }
    }
    func finishSet() { finishWaiter?.resume(); finishWaiter = nil }
    func getFrequency(vfo: VFO) async throws -> UInt64 { events.append("get"); return 14_000_000 }
    func setMode(_ mode: Mode, vfo: VFO) async throws {}
    func getMode(vfo: VFO) async throws -> Mode { .usb }
    func setPTT(_ enabled: Bool) async throws {}
    func getPTT() async throws -> Bool { false }
    func selectVFO(_ vfo: VFO) async throws {}
}
