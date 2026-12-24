import Foundation
import Testing
@testable import RigControl

/// Pre-v1.5.0 review C1 and I1: an unkey must reach the radio from a
/// cancelled task, and must not wait behind queued CAT transactions.
/// v1.2.17 (no gate) wrote the unkey at once in both cases.
@Suite struct UnkeyPriorityTests {

    /// Runs `body` in a task that is already cancelled when `body` starts.
    private func inCancelledTask(_ body: @escaping @Sendable () async throws -> Void) async -> Result<Void, any Error> {
        await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                try await body()
                return .success(())
            } catch {
                return .failure(error)
            }
        }.value
    }

    private func controller(_ radio: RadioDefinition, replies: [Data: Data]) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connectAnsweringK2()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        for (command, reply) in replies {
            await mock.setResponse(for: command, response: reply)
        }
        return (rig, mock)
    }

    private static func ascii(_ text: String) -> Data { Data(text.utf8) }
    private static let ic7300Unkey = Data([0xFE, 0xFE, 0x94, 0xE0, 0x1C, 0x00, 0x00, 0xFD])

    @Test(arguments: [
        (RadioDefinition.Kenwood.ts590SG, [ascii("ID;"): ascii("ID021;")], ascii("RX;")),
        (.Yaesu.ftdx10, [ascii("ID;"): ascii("ID0761;")], ascii("TX0;")),
        (.Elecraft.k3, [ascii("ID;"): ascii("ID017;")], ascii("RX;")),
        (.Icom.ic7300(), [ic7300Unkey: Data([0xFE, 0xFE, 0xE0, 0x94, 0xFB, 0xFD])], ic7300Unkey),
    ])
    func unkeyFromACancelledTaskIsSent(radio: RadioDefinition, replies: [Data: Data], unkey: Data) async throws {
        let (rig, mock) = try await controller(radio, replies: replies)
        let result = await inCancelledTask { try await rig.setPTT(false) }
        #expect(throws: Never.self) { try result.get() }
        #expect(await mock.recordedWrites.first == unkey)
    }

    @Test func keyingFromACancelledTaskIsNotSent() async throws {
        let (rig, mock) = try await controller(.Kenwood.ts590SG, replies: [Self.ascii("ID;"): Self.ascii("ID021;")])
        let result = await inCancelledTask { try await rig.setPTT(true) }
        #expect(throws: CancellationError.self) { try result.get() }
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// Review 2026-12-08 S1: a key cancelled after `TX;` was written (here
    /// during the Kenwood 50 ms settle) leaves the radio keyed. The cache
    /// must then read as keyed, so the keyed-state guards stay closed, until
    /// an unkey. Since bench 2026-12-10 the written key runs to completion
    /// (settle and verification) instead of throwing `CancellationError`.
    @Test func aKeyCancelledAfterItsWriteIsCachedAsKeyed() async throws {
        let (rig, mock) = try await controller(.Kenwood.ts590SG, replies: [Self.ascii("ID;"): Self.ascii("ID021;")])
        let key = Task { try await rig.setPTT(true) }
        while await !mock.recordedWrites.contains(Self.ascii("TX;")) { await Task.yield() }
        key.cancel()
        await #expect(throws: Never.self) { try await key.value }
        #expect(await rig.lastKnownPTT)

        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.getChannel(target: "VFOA", readOnly: 0)).returnCode == .rejected)

        try await rig.setPTT(false)
        #expect(await !rig.lastKnownPTT)
    }

    @Test func rigctldUnkeyFromACancelledTaskIsSent() async throws {
        let (rig, mock) = try await controller(.Kenwood.ts590SG, replies: [Self.ascii("ID;"): Self.ascii("ID021;")])
        let handler = RigctldCommandHandler(rigController: rig)
        let code = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await handler.handle(.setPTT(enabled: false)).returnCode
        }.value
        #expect(code == .ok)
        #expect(await mock.recordedWrites.first == Self.ascii("RX;"))
    }

    /// Three frequency reads are queued behind one whose reply is held; the
    /// unkey, called last, is written as soon as the held read finishes.
    @Test func unkeyGoesAheadOfQueuedReads() async throws {
        let transport = HeldReplyTransport(replies: [
            "FA;": "FA00014074000;", "ID;": "ID021;", "RX;": "",
        ])
        let rig = try RigController(radio: .Kenwood.ts590SG, transport: transport)
        try await rig.connectAnsweringK2()
        let kenwood = try #require(await rig.rawProtocol as? KenwoodProtocol)
        let gate = await kenwood.transactionGate
        await transport.hold()
        await transport.resetWrites()

        var reads: [Task<UInt64, any Error>] = []
        for queued in 0..<3 {
            reads.append(Task { try await rig.frequency(vfo: .a, cached: false) })
            while await gate.waitingCount < queued { await Task.yield() }
        }
        while await transport.pendingReads < 1 { await Task.yield() }
        while await gate.waitingCount < 2 { await Task.yield() }
        let unkey = Task { try await rig.setPTT(false) }
        while await gate.waitingCount < 3 { await Task.yield() }

        await transport.release()
        try await unkey.value
        for read in reads { #expect(try await read.value == 14_074_000) }
        #expect(await transport.writes.filter { $0 != "ID;" } == ["FA;", "RX;", "FA;", "FA;"])
    }
}

/// Text transport whose replies can be held: while held, each read waits
/// until ``release()``.
private actor HeldReplyTransport: SerialTransport {
    private let replies: [String: String]
    private var held = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private(set) var writes: [String] = []
    private var open = false

    init(replies: [String: String]) { self.replies = replies }

    var pendingReads: Int { waiting.count }
    func hold() { held = true }
    func resetWrites() { writes = [] }
    func release() {
        held = false
        waiting.forEach { $0.resume() }
        waiting = []
    }

    func open() async throws { open = true }
    func close() async { open = false }
    var isOpen: Bool { open }
    func write(_ data: Data) async throws { writes.append(String(decoding: data, as: UTF8.self)) }
    func flush() async throws {}
    func setDTR(_ enabled: Bool) async throws {}
    func setRTS(_ enabled: Bool) async throws {}

    func read(timeout: TimeInterval) async throws -> Data {
        if held { await withCheckedContinuation { waiting.append($0) } }
        guard let last = writes.last, let reply = replies[last], !reply.isEmpty else {
            throw RigError.timeout
        }
        return Data(reply.utf8)
    }

    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        try await read(timeout: timeout)
    }
}
