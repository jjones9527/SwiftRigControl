import Foundation
import Testing
@testable import RigControl

/// K3 / K3S readback and VFO-step fixes from Hamlib `d0b184f` (extended AGC
/// and noise-blanker replies) and `7d35955` (VFO-targeted tuning steps).
@Suite struct ElecraftK3UpstreamTests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    private func make(_ radio: RadioDefinition) async throws -> (MockTransport, ElecraftProtocol) {
        let mock = MockTransport()
        let proto = try #require(radio.createProtocol(transport: mock) as? ElecraftProtocol)
        try await proto.connectAnsweringK2()
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID017;"))
        return (mock, proto)
    }

    private func sent(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    private static let idReply = ascii("ID017;")

    /// rigctld `I` on a K3/K3S that is not transmitting uses the combined
    /// verified transaction: VFO B first, then split (rig.c:4901).
    @Test func rigctldK3SplitFrequencyUsesCombinedTransaction() async throws {
        let rig = try RigController(radio: .Elecraft.k3, connection: .mock)
        try await rig.connectAnsweringK2()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setChunkedResponse([
            Self.ascii("FB00007000000;"), Self.idReply, Self.ascii("FB00007075000;"),
            Self.ascii("FT0;"), Self.idReply, Self.ascii("FT1;"),
        ])

        let response = await RigctldCommandHandler(rigController: rig)
            .handle(.setSplitFrequency(hz: 7_075_000))

        #expect(response.returnCode == .ok)
        #expect(await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) } == [
            "FB;", "FB00007075000;", "ID;", "FB;", "FT;", "FT1;", "ID;", "FT;",
        ])
    }

    @Test func k3SplitRefusalIsReported() async throws {
        let (mock, k3) = try await make(.Elecraft.k3)
        // Incompatible modes or band recall leave split off (e49e472).
        await mock.setChunkedResponse([Self.ascii("FT0;"), Self.idReply, Self.ascii("FT0;")])
        await #expect(throws: RigError.self) { try await k3.setSplit(true) }
    }

    @Test(arguments: [
        ("GT000;", AGCSpeed.off), ("GT002;", .fast), ("GT004;", .slow),
        // K22 form: the last digit is the enable bit, independent of speed.
        ("GT0021;", .fast), ("GT0041;", .slow), ("GT0020;", .off), ("GT0040;", .off),
    ])
    func k3AGCReadsBothReplyForms(reply: String, speed: AGCSpeed) async throws {
        let (mock, k3) = try await make(.Elecraft.k3)
        await mock.setResponse(for: Self.ascii("GT;"), response: Self.ascii(reply))
        #expect(try await k3.getAGC() == speed)
    }

    @Test(arguments: ["GT001;", "GT102;", "GT0002;", "GT0022;", "GT00;", "GT00211;"])
    func k3AGCRejectsMalformedReplies(reply: String) async throws {
        let (mock, k3) = try await make(.Elecraft.k3S)
        await mock.setResponse(for: Self.ascii("GT;"), response: Self.ascii(reply))
        await #expect(throws: RigError.invalidResponse) { _ = try await k3.getAGC() }
    }

    @Test(arguments: [("NB0;", false), ("NB1;", true), ("NB00;", false), ("NB10;", true)])
    func k3NoiseBlankerAcceptsBothForms(reply: String, enabled: Bool) async throws {
        let (mock, k3) = try await make(.Elecraft.k3)
        await mock.setResponse(for: Self.ascii("NB;"), response: Self.ascii(reply))
        let nb = try await k3.getNoiseBlanker()
        #expect((nb != .off) == enabled)
    }

    @Test(arguments: ["NB2;", "NB11;", "NB;", "NB100;"])
    func k3NoiseBlankerRejectsBadSuffix(reply: String) async throws {
        let (mock, k3) = try await make(.Elecraft.k3)
        await mock.setResponse(for: Self.ascii("NB;"), response: Self.ascii(reply))
        await #expect(throws: RigError.invalidResponse) { _ = try await k3.getNoiseBlanker() }
    }

    @Test func k3StepsVFOBWithUPBAndDNB() async throws {
        let (mock, k3) = try await make(.Elecraft.k3)
        try await k3.performVFOOperation(.stepUp, vfo: .b)
        try await k3.performVFOOperation(.stepDown, vfo: .b)
        try await k3.performVFOOperation(.stepUp, vfo: .a)
        #expect(await sent(mock) == ["UPB;", "ID;", "DNB;", "ID;", "UP;", "ID;"])
    }

    @Test func otherModelsRejectVFOBStepsBeforeWriting() async throws {
        for radio in [RadioDefinition.Elecraft.k4, .Elecraft.kx3] {
            let (mock, proto) = try await make(radio)
            await #expect(throws: RigError.self) { try await proto.performVFOOperation(.stepUp, vfo: .b) }
            #expect(await sent(mock).isEmpty)
        }
        let (mock, k3) = try await make(.Elecraft.k3)
        await #expect(throws: RigError.self) { try await k3.performVFOOperation(.bandUp, vfo: .b) }
        #expect(await sent(mock).isEmpty)
    }
}
