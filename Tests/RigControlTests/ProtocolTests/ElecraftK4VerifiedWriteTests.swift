import Foundation
import Testing
@testable import RigControl

/// K4 frequency and split writes verified by readback, after Hamlib `8963b31`
/// (k3.c `k4_set_freq`, `k4_set_split_vfo`, `k4_confirm_value`).
@Suite struct ElecraftK4VerifiedWriteTests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }
    private static let id = ascii("ID017;")

    private func make(_ radio: RadioDefinition = .Elecraft.k4) async throws -> (MockTransport, ElecraftProtocol) {
        let mock = MockTransport()
        let proto = try #require(radio.createProtocol(transport: mock) as? ElecraftProtocol)
        try await proto.connect()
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
        let (mock, k4) = try await make()
        await mock.setChunkedResponse([Self.ascii("FA00007000000;"), Self.id] +
            Array(repeating: Self.ascii("FA00007000000;"), count: 40))
        await #expect(throws: RigError.self) { try await k4.setFrequency(14_074_000, vfo: .a) }
        let writes = await sent(mock)
        #expect(writes.filter { $0 == "FA00014074000;" }.count == 1)
    }

    @Test(arguments: ["FA14074000;", "FA0001407400x;", "FA00099999999;", "FA00000050000;", "FB00014074000;"])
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
}
