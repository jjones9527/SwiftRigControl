import Testing
@testable import RigControl

/// `.toggle` on the dummy radio selects the other VFO, as Hamlib's dummy
/// does (`dummy_vfo_op`, `rigs/dummy/dummy.c:2212-2224` at ba5c3640c);
/// `.exchange` is the op that swaps the frequencies.
@Suite struct DummyVFOToggleTests {

    private func connected() async throws -> DummyCATProtocol {
        let proto = DummyCATProtocol(transport: MockSerialTransport())
        try await proto.connect()
        try await proto.setFrequency(7_074_000, vfo: .a)
        try await proto.setFrequency(14_074_000, vfo: .b)
        return proto
    }

    @Test func toggleSelectsTheOtherVFOWithoutSwapping() async throws {
        let proto = try await connected()
        try await proto.performVFOOperation(.toggle)
        #expect(try await proto.getFrequency(vfo: .a) == 7_074_000)
        #expect(try await proto.getFrequency(vfo: .b) == 14_074_000)
        // B is now current, so copy sends B to A.
        try await proto.performVFOOperation(.copyVFO)
        #expect(try await proto.getFrequency(vfo: .a) == 14_074_000)
    }

    @Test func toggleTwiceReturnsToA() async throws {
        let proto = try await connected()
        try await proto.performVFOOperation(.toggle)
        try await proto.performVFOOperation(.toggle)
        try await proto.performVFOOperation(.copyVFO)
        #expect(try await proto.getFrequency(vfo: .b) == 7_074_000)
    }

    @Test func exchangeStillSwaps() async throws {
        let proto = try await connected()
        try await proto.performVFOOperation(.exchange)
        #expect(try await proto.getFrequency(vfo: .a) == 14_074_000)
        #expect(try await proto.getFrequency(vfo: .b) == 7_074_000)
    }

    /// Hamlib answers -RIG_EVFO when neither A nor B is current.
    @Test func toggleOffVFOAOrBIsRefused() async throws {
        let proto = try await connected()
        try await proto.selectVFO(.main)
        await #expect(throws: RigError.self) { try await proto.performVFOOperation(.toggle) }
        #expect(throws: RigError.self) { try DummyCATProtocol.toggledVFO(from: .sub) }
    }
}
