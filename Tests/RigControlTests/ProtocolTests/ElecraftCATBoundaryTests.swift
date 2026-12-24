import Foundation
import Testing
@testable import RigControl

/// K4 CAT boundary recovery, after Hamlib `98700ea` ("track and recover K4
/// CAT exchanges"). A reply that arrives after its read timed out must not
/// be taken as the answer to the next query.
@Suite struct ElecraftCATBoundaryTests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    private func make(_ radio: RadioDefinition) async throws -> (MockTransport, ElecraftProtocol) {
        let mock = MockTransport()
        let proto = try #require(radio.createProtocol(transport: mock) as? ElecraftProtocol)
        try await proto.connectAnsweringK2()
        await mock.reset()
        return (mock, proto)
    }

    private func sent(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    @Test func k4DiscardsLateReplyAfterTimeout() async throws {
        let (mock, proto) = try await make(.Elecraft.k4)
        await mock.setShouldThrowOnRead(true)
        await #expect(throws: RigError.timeout) { _ = try await proto.getFrequency(vfo: .a) }

        // The FA reply for the timed-out query arrives late, before the
        // ID boundary reply and the real answer to the next query.
        await mock.setShouldThrowOnRead(false)
        await mock.reset()
        await mock.setChunkedResponse([
            Self.ascii("FA00014074000;"), Self.ascii("ID017;"), Self.ascii("FA00007074000;"),
        ])
        #expect(try await proto.getFrequency(vfo: .a) == 7_074_000)
        #expect(await mock.recordedOperations.first == .flush)
        #expect(await sent(mock) == ["ID;", "FA;"])

        // Recovered: the following operation needs no boundary.
        await mock.reset()
        await mock.setResponse(for: Self.ascii("FA;"), response: Self.ascii("FA00007074000;"))
        _ = try await proto.getFrequency(vfo: .a)
        #expect(await sent(mock) == ["FA;"])
    }

    @Test func k4FailsClosedWhenNoIDReplyArrives() async throws {
        let (mock, proto) = try await make(.Elecraft.k4)
        await mock.setShouldThrowOnRead(true)
        await #expect(throws: RigError.timeout) { _ = try await proto.getFrequency(vfo: .a) }

        // Only stale FA frames: the boundary cannot be confirmed.
        await mock.setShouldThrowOnRead(false)
        await mock.reset()
        await mock.setChunkedResponse(Array(repeating: Self.ascii("FA00014074000;"),
                                            count: ElecraftProtocol.boundaryRecoveryFrameBudget))
        await #expect(throws: RigError.invalidResponse) { _ = try await proto.getFrequency(vfo: .a) }
        #expect(await sent(mock) == ["ID;"])

        // Still lost, so the next operation tries the boundary again.
        await mock.reset()
        await mock.setChunkedResponse([Self.ascii("ID017;"), Self.ascii("FA00007074000;")])
        #expect(try await proto.getFrequency(vfo: .a) == 7_074_000)
        #expect(await sent(mock) == ["ID;", "FA;"])
    }

    @Test func k4RejectionDoesNotNeedBoundary() async throws {
        let (mock, proto) = try await make(.Elecraft.k4)
        // `?;` then the ID reply: sendSetCommand consumes both.
        await mock.setChunkedResponse([Self.ascii("?;"), Self.ascii("ID017;")])
        await #expect(throws: RigError.self) { try await proto.setMode(.usb, vfo: .a) }

        await mock.reset()
        await mock.setResponse(for: Self.ascii("FA;"), response: Self.ascii("FA00014074000;"))
        _ = try await proto.getFrequency(vfo: .a)
        #expect(await sent(mock) == ["FA;"])
    }

    @Test func k3KeepsExistingBehaviourAfterTimeout() async throws {
        let (mock, proto) = try await make(.Elecraft.k3)
        await mock.setShouldThrowOnRead(true)
        await #expect(throws: RigError.timeout) { _ = try await proto.getFrequency(vfo: .a) }

        await mock.setShouldThrowOnRead(false)
        await mock.reset()
        await mock.setResponse(for: Self.ascii("FA;"), response: Self.ascii("FA00014074000;"))
        _ = try await proto.getFrequency(vfo: .a)
        #expect(await sent(mock) == ["FA;"])
    }
}
