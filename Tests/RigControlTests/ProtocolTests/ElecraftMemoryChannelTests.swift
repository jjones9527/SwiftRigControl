import Foundation
import Testing
@testable import RigControl

/// Elecraft memory recall. K3 family: `MCnnn;`, regular memories 000-099 and
/// per-band quick memories 100-199 (K3S/K3/KX3/KX2 Programmer's Reference
/// rev. G4, MC, p. 15). Hamlib has no Elecraft `set_mem` or channel routine,
/// and CAT cannot read or write a memory's contents, so the content API
/// refuses. The K2's KIO2 reference (rev E) has no `MC` at all. Mock-tested only.
@Suite struct ElecraftMemoryChannelTests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    private func connect(_ definition: RadioDefinition) async throws -> (MockTransport, ElecraftProtocol) {
        let mock = MockTransport()
        let proto = try #require(definition.createProtocol(transport: mock) as? ElecraftProtocol)
        try await proto.connectAnsweringK2()
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID017;"))
        return (mock, proto)
    }

    private func sent(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    /// Memory 000 is a regular memory; through v1.6.0 it was refused.
    /// 103 is M4 on band 0, 199 is M4 on band 24.
    @Test(arguments: [RadioDefinition.Elecraft.k3, .Elecraft.k3S, .Elecraft.kx3, .Elecraft.kx2])
    func k3FamilyRecallsRegularAndQuickMemories(radio: RadioDefinition) async throws {
        let (mock, proto) = try await connect(radio)
        for (number, wire) in [(0, "MC000;"), (99, "MC099;"), (103, "MC103;"), (199, "MC199;")] {
            try await proto.recallMemoryChannel(number)
            #expect(await sent(mock).filter { $0.hasPrefix("MC") }.last == wire, "\(number)")
        }
    }

    /// The count is the regular memories 000-099; 100-199 are the per-band
    /// quick memories, which recall also reaches (rev. G4, MC, p. 15). Hamlib's
    /// K3-family chan_lists have no memory rows (k3.c:273-277 at ba5c3640c).
    @Test(arguments: [RadioDefinition.Elecraft.k3, .Elecraft.k3S, .Elecraft.kx3, .Elecraft.kx2])
    func k3FamilyCountsTheRegularMemories(radio: RadioDefinition) async throws {
        let (mock, proto) = try await connect(radio)
        #expect(try await proto.getMemoryChannelCount() == 100)
        try await proto.recallMemoryChannel(99)
        try await proto.recallMemoryChannel(100)
        await #expect(throws: RigError.self) { try await proto.recallMemoryChannel(200) }
        #expect(await sent(mock).filter { $0.hasPrefix("MC") } == ["MC099;", "MC100;"])
    }

    @Test func k3FamilyReadsMemoryZero() async throws {
        let (mock, proto) = try await connect(.Elecraft.k3)
        await mock.setResponse(for: Self.ascii("MC;"), response: Self.ascii("MC000;"))
        #expect(try await proto.currentMemoryChannel() == 0)
        #expect(await sent(mock) == ["MC;"])
    }

    /// Through v1.6.0 `setMemoryChannel` sent `MCnnn;` (a recall that stores
    /// nothing) and `getMemoryChannel` read `MC;` and the VFO whatever number
    /// was asked for. CAT has no memory-content command, so both now refuse
    /// before any I/O.
    @Test(arguments: [RadioDefinition.Elecraft.k3, .Elecraft.kx3])
    func contentReadAndWriteAreRefusedBeforeIO(radio: RadioDefinition) async throws {
        let (mock, proto) = try await connect(radio)
        let channel = MemoryChannel(number: 1, frequency: 14_074_000, mode: .usb)
        for error in [
            await #expect(throws: RigError.self) { try await proto.setMemoryChannel(channel) },
            await #expect(throws: RigError.self) { _ = try await proto.getMemoryChannel(1) },
        ] {
            guard case .unsupportedOperation? = error else { Issue.record("\(String(describing: error))"); continue }
        }
        #expect(await mock.recordedWrites.isEmpty)
        #expect(await proto.memoryContentAccess == .none)
    }

    /// The K2 has no `MC`; both directions refuse before any I/O rather than
    /// sending a command the radio ignores.
    @Test func k2HasNoMemoryChannelCommand() async throws {
        let (mock, proto) = try await connect(.Elecraft.k2)
        let channel = MemoryChannel(number: 1, frequency: 0, mode: .usb)
        await #expect(throws: RigError.self) { try await proto.setMemoryChannel(channel) }
        await #expect(throws: RigError.self) { _ = try await proto.getMemoryChannel(1) }
        await #expect(throws: RigError.self) { try await proto.recallMemoryChannel(1) }
        await #expect(throws: RigError.self) { _ = try await proto.currentMemoryChannel() }
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// With no `MC`, the K2 reports no CAT-reachable memories: 0, the count
    /// Icom models without a channel list report (IC-R6). Through v1.6.0 it
    /// said 10, the K2's front-panel memories.
    @Test func k2ReportsNoMemoryChannels() async throws {
        let (mock, proto) = try await connect(.Elecraft.k2)
        #expect(try await proto.getMemoryChannelCount() == 0)
        #expect(await mock.recordedWrites.isEmpty)
    }
}
