import Foundation
import Testing
@testable import RigControl

/// K4 frequency and split writes verified by readback, after Hamlib `8963b31`
/// (k3.c `k4_set_freq`, `k4_set_split_vfo`, `k4_confirm_value`).
@Suite struct ElecraftK4VerifiedWriteTests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }
    private static let id = ascii("ID017;")

    /// - Parameter confirmWindow: Replaces the K4's one-second confirmation
    ///   window, so a stalled CI runner cannot expire it while the scripted
    ///   replies are read; `nil` keeps the radio's own timeout.
    private func make(
        _ radio: RadioDefinition = .Elecraft.k4,
        confirmWindow: TimeInterval? = 10
    ) async throws -> (MockTransport, ElecraftProtocol) {
        let mock = MockTransport()
        let proto = try #require(radio.createProtocol(transport: mock) as? ElecraftProtocol)
        await proto.overrideK4ConfirmWindow(confirmWindow)
        try await proto.connectAnsweringK2()
        await mock.reset()
        return (mock, proto)
    }

    private func sent(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    @Test func frequencyChangeIsSentOnceAndConfirmedTwice() async throws {
        let (mock, k4) = try await make()
        await mock.setChunkedResponse([
            Self.ascii("FA00007000000;"), Self.id,
            Self.ascii("FA00014074000;"), Self.ascii("FA00014074000;"),
        ])
        try await k4.setFrequency(14_074_000, vfo: .a)
        #expect(await sent(mock) == ["FA;", "FA00014074000;", "ID;", "FA;", "FA;"])
    }

    @Test func alreadyTunedFrequencyIsConfirmedWithoutWriting() async throws {
        let (mock, k4) = try await make()
        await mock.setResponse(for: Self.ascii("FA;"), response: Self.ascii("FA00014074000;"))
        try await k4.setFrequency(14_074_000, vfo: .a)
        #expect(await sent(mock) == ["FA;", "FA;"])
    }

    @Test func retainedOldFrequencyIsReportedAsRefusal() async throws {
        // Retention is judged when the real window ends, so keep it.
        let (mock, k4) = try await make(confirmWindow: nil)
        await mock.setChunkedResponse([Self.ascii("FA00007000000;"), Self.id] +
            Array(repeating: Self.ascii("FA00007000000;"), count: 40))
        await #expect(throws: RigError.self) { try await k4.setFrequency(14_074_000, vfo: .a) }
        let writes = await sent(mock)
        #expect(writes.filter { $0 == "FA00014074000;" }.count == 1)
    }

    @Test(arguments: ["FA14074000;", "FA0001407400x;", "FA00000099999;", "FA00000050000;", "FB00014074000;"])
    func malformedOrOutOfRangeFrequencyRepliesAreRejected(reply: String) async throws {
        let (mock, k4) = try await make()
        await mock.setResponse(for: Self.ascii("FA;"), response: Self.ascii(reply))
        await #expect(throws: RigError.invalidResponse) { try await k4.setFrequency(14_074_000, vfo: .a) }
        #expect(await sent(mock) == ["FA;"])
    }

    @Test func splitUsesFTAloneBecauseFRCancelsK4Split() async throws {
        let (mock, k4) = try await make()
        await mock.setChunkedResponse([Self.ascii("FT0;"), Self.id, Self.ascii("FT1;"), Self.ascii("FT1;")])
        try await k4.setSplit(true)
        let writes = await sent(mock)
        #expect(writes == ["FT;", "FT1;", "ID;", "FT;", "FT;"])
        #expect(!writes.contains { $0.hasPrefix("FR") })
    }

    @Test(arguments: ["FT2;", "FT;", "FT10;"])
    func malformedSplitRepliesAreRejected(reply: String) async throws {
        let (mock, k4) = try await make()
        await mock.setResponse(for: Self.ascii("FT;"), response: Self.ascii(reply))
        await #expect(throws: RigError.invalidResponse) { try await k4.setSplit(true) }
    }

    @Test func kx3KeepsTheGenericSplitSequence() async throws {
        let (mock, kx3) = try await make(.Elecraft.kx3)
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.id)
        try await kx3.setSplit(true)
        #expect(await sent(mock) == ["FR0;", "ID;", "FT1;", "ID;"])
    }

    // MARK: One deadline across readbacks (Hamlib db99ad4)

    @Test func lateMatchingReadbackCannotTurnAnExpiredConfirmationIntoSuccess() async throws {
        let transport = ScriptedDelayTransport()
        let k4 = try #require(RadioDefinition.Elecraft.k4.createProtocol(transport: transport) as? ElecraftProtocol)
        try await k4.connectAnsweringK2()
        // Pre-read old value, ID after the write, then two matching confirmations.
        // The first arrives at 0.7 s, the second 0.5 s after that: 1.25 s, past the
        // K4's one-second deadline. Before db99ad4 the second read got a fresh
        // timeout and the late match counted as success.
        await transport.script([
            (0, Self.ascii("FA00007000000;")), (0, Self.id),
            (0.7, Self.ascii("FA00014074000;")), (0.5, Self.ascii("FA00014074000;")),
        ])
        await #expect(throws: RigError.timeout) { try await k4.setFrequency(14_074_000, vfo: .a) }
        let timeouts = await transport.readTimeouts
        // The first two reads are the pre-read and the write's `ID`; the rest are
        // confirmations. Normally there are two and the second waited only for what
        // was left. On a stalled runner the first reply can complete past the
        // deadline, which ends the loop after one read (still a timeout, as Hamlib);
        // that is not a failure of the shared deadline (Intel CI, 2026-12-28).
        let confirmations = Array(timeouts.dropFirst(2))
        #expect((1...2).contains(confirmations.count))
        #expect(confirmations.allSatisfy { $0 <= 1.0 })
        if confirmations.count == 2 {
            #expect(confirmations[1] < 0.4)
        }
    }

    @Test func promptConfirmationStillSucceeds() async throws {
        let transport = ScriptedDelayTransport()
        let k4 = try #require(RadioDefinition.Elecraft.k4.createProtocol(transport: transport) as? ElecraftProtocol)
        // 0.2 s of scripted delay must not race a stalled runner against 1 s.
        await k4.overrideK4ConfirmWindow(5)
        try await k4.connectAnsweringK2()
        await transport.script([
            (0, Self.ascii("FA00007000000;")), (0, Self.id),
            (0.1, Self.ascii("FA00014074000;")), (0.1, Self.ascii("FA00014074000;")),
        ])
        try await k4.setFrequency(14_074_000, vfo: .a)
    }
}
