import Foundation
import Testing
@testable import RigControl

/// Elecraft ports from the Hamlib digest c615128f2..814b01163:
/// K3S attenuation in dB (5a880dd70), the K3/K3S squelch status from `IC`
/// (28189d1ab) and the K4 noise blanker on the selected receiver (d9940a8a7).
@Suite struct ElecraftHamlibDigest20261222Tests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    /// Hamlib's own fixtures (`tests/testelecraft.c:4415`, `4509`).
    static let k3Options = "OM AP----------;"
    static let k3sOptions = "OM AP--------R-;"

    private func connect(_ definition: RadioDefinition, options: String, mcu: String = "RVM05.67;")
        async throws -> (MockTransport, ElecraftProtocol) {
        let mock = MockTransport()
        let proto = try #require(definition.createProtocol(transport: mock) as? ElecraftProtocol)
        try await proto.connectAnsweringK2()
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID017;"))
        await mock.setResponse(for: Self.ascii("OM;"), response: Self.ascii(options))
        await mock.setResponse(for: Self.ascii("RVM;"), response: Self.ascii(mcu))
        return (mock, proto)
    }

    private func sent(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: - K3S attenuation (k3.c:2603-2614, 2921-2937 at 814b01163)

    @Test(arguments: [RadioDefinition.Elecraft.k3S, .Elecraft.k3])
    func k3sSendsDecibelsWhicheverModelItWasConnectedAs(radio: RadioDefinition) async throws {
        let (mock, k3s) = try await connect(radio, options: Self.k3sOptions)
        try await k3s.setAttenuator(5)
        try await k3s.setAttenuator(15)
        try await k3s.setAttenuator(0)
        // OM is read once per connection.
        #expect(await sent(mock).filter { $0 != "ID;" } == ["OM;", "RA05;", "RA15;", "RA00;"])
    }

    @Test func k3sTenDecibelsUsesTheRA01AliasFromMCU535() async throws {
        let (mock, k3s) = try await connect(.Elecraft.k3S, options: Self.k3sOptions, mcu: "RVM05.35;")
        try await k3s.setAttenuator(10)
        #expect(await sent(mock).filter { $0 != "ID;" } == ["OM;", "RVM;", "RA01;"])
    }

    @Test(arguments: ["RVM05.34;", "RVM99.99;", "?;"])
    func k3sTenDecibelsIsRA10BeforeMCU535(mcu: String) async throws {
        let (mock, k3s) = try await connect(.Elecraft.k3S, options: Self.k3sOptions, mcu: mcu)
        try await k3s.setAttenuator(10)
        #expect(await sent(mock).filter { $0 != "ID;" } == ["OM;", "RVM;", "RA10;"])
    }

    @Test(arguments: [1, 6, 12, 20, -5])
    func k3sRefusesOtherLevelsBeforeWriting(dB: Int) async throws {
        let (mock, k3s) = try await connect(.Elecraft.k3S, options: Self.k3sOptions)
        await #expect(throws: RigError.self) { try await k3s.setAttenuator(dB) }
        #expect(await sent(mock) == ["OM;"])
    }

    @Test(arguments: [("RA00;", 0), ("RA01;", 10), ("RA05;", 5), ("RA10;", 10), ("RA15;", 15)])
    func k3sReadsDecibels(reply: String, dB: Int) async throws {
        let (mock, k3s) = try await connect(.Elecraft.k3S, options: Self.k3sOptions)
        await mock.setResponse(for: Self.ascii("RA;"), response: Self.ascii(reply))
        #expect(try await k3s.getAttenuator() == dB)
    }

    @Test(arguments: ["RA02;", "RA20;", "RA1;", "RA010;", "RAx5;"])
    func k3sRefusesOtherReplies(reply: String) async throws {
        let (mock, k3s) = try await connect(.Elecraft.k3S, options: Self.k3sOptions)
        await mock.setResponse(for: Self.ascii("RA;"), response: Self.ascii(reply))
        await #expect(throws: RigError.invalidResponse) { _ = try await k3s.getAttenuator() }
    }

    @Test func aK3WithoutTheRFBoardKeepsTheStepCodes() async throws {
        let (mock, k3) = try await connect(.Elecraft.k3S, options: Self.k3Options)
        try await k3.setAttenuator(6)
        #expect(await sent(mock).filter { $0 != "ID;" } == ["OM;", "RA01;"])
        await mock.setResponse(for: Self.ascii("RA;"), response: Self.ascii("RA01;"))
        #expect(try await k3.getAttenuator() == 10)
    }

    // MARK: - K3/K3S squelch from IC (k3.c:1790-1830 at 814b01163)

    private func icReply(_ bytes: [UInt8]) -> Data { Data([UInt8(ascii: "I"), UInt8(ascii: "C")] + bytes + [0x3B]) }

    @Test(arguments: [
        (UInt8(0x80), false, true), (0x90, false, false), (0x88, false, true),
        (0x88, true, false), (0x90, true, true),
    ])
    func k3ReadsSquelchFromIC(statusE: UInt8, sub: Bool, open: Bool) async throws {
        let (mock, k3) = try await connect(.Elecraft.k3, options: Self.k3Options)
        await mock.setResponse(for: Self.ascii("IC;"), response: icReply([0x80, 0x81, 0x80, 0x80, statusE]))
        #expect(try await k3.getDCD(vfo: sub ? .sub : .a) == open)
        #expect(await sent(mock) == ["RVM;", "IC;"])
    }

    @Test func k3sAlsoReadsIC() async throws {
        let (mock, k3s) = try await connect(.Elecraft.k3S, options: Self.k3sOptions)
        await mock.setResponse(for: Self.ascii("IC;"), response: icReply([0x80, 0x80, 0x80, 0x80, 0x90]))
        #expect(try await k3s.getDCD(vfo: .main) == false)
    }

    @Test(arguments: ["RVM03.75;", "RVM99.99;", "?;"])
    func k3BeforeMCU376CannotReportSquelch(mcu: String) async throws {
        let (mock, k3) = try await connect(.Elecraft.k3, options: Self.k3Options, mcu: mcu)
        await #expect(throws: RigError.self) { _ = try await k3.getDCD(vfo: .a) }
        #expect(await sent(mock) == ["RVM;"])
    }

    @Test func staleOrOffSubReceiverFlagsAreUnavailable() async throws {
        let (mock, k3) = try await connect(.Elecraft.k3, options: Self.k3Options)
        // Byte a bit 6: BSET, flags may be stale.
        await mock.setResponse(for: Self.ascii("IC;"), response: icReply([0xC0, 0x81, 0x80, 0x80, 0x80]))
        await #expect(throws: RigError.self) { _ = try await k3.getDCD(vfo: .a) }
        // Byte b bit 0 clear: the sub receiver is off.
        await mock.setResponse(for: Self.ascii("IC;"), response: icReply([0x80, 0x80, 0x80, 0x80, 0x80]))
        await #expect(throws: RigError.self) { _ = try await k3.getDCD(vfo: .sub) }
        #expect(try await k3.getDCD(vfo: .a))
    }

    @Test(arguments: [[UInt8]([0x80, 0x80, 0x80, 0x80]), [0x80, 0x80, 0x00, 0x80, 0x80], [0x80, 0x80, 0x80, 0x80, 0x80, 0x80]])
    func malformedICIsAProtocolError(bytes: [UInt8]) async throws {
        let (mock, k3) = try await connect(.Elecraft.k3, options: Self.k3Options)
        await mock.setResponse(for: Self.ascii("IC;"), response: icReply(bytes))
        await #expect(throws: RigError.invalidResponse) { _ = try await k3.getDCD(vfo: .a) }
    }

    // MARK: - K4 noise blanker on the selected receiver (k3.c:3483-3535 at 814b01163)

    private func k4() async throws -> (MockTransport, ElecraftProtocol) {
        try await connect(.Elecraft.k4, options: Self.k3Options)
    }

    @Test(arguments: [
        ("NB0;", NoiseBlanker.off), ("NB1;", .enabled()), ("NB00;", .off), ("NB10;", .enabled()),
        ("NB071;", .enabled(level: 7)), ("NB070;", .off), ("NB0712;", .enabled(level: 7)),
        ("NB1500;", .off), ("NB1512;", .enabled(level: 15)),
    ])
    func k4ReadsEveryReplyForm(reply: String, expected: NoiseBlanker) async throws {
        let (mock, k4) = try await k4()
        await mock.setResponse(for: Self.ascii("NB;"), response: Self.ascii(reply))
        #expect(try await k4.getNoiseBlanker() == expected)
    }

    @Test(arguments: ["NB11;", "NB2;", "NB0731;", "NB1611;", "NB07x;", "NB07111;", "NB;"])
    func k4RefusesOtherReplies(reply: String) async throws {
        let (mock, k4) = try await k4()
        await mock.setResponse(for: Self.ascii("NB;"), response: Self.ascii(reply))
        await #expect(throws: RigError.invalidResponse) { _ = try await k4.getNoiseBlanker() }
    }

    @Test func k4NoiseBlankerFollowsTheSelectedReceiver() async throws {
        let (mock, k4) = try await k4()
        try await k4.selectVFO(.b)
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID017;"))
        await mock.setResponse(for: Self.ascii("NB$;"), response: Self.ascii("NB$0911;"))
        #expect(try await k4.getNoiseBlanker() == .enabled(level: 9))
        try await k4.setNoiseBlanker(.off)
        try await k4.setNoiseBlanker(.enabled(level: 4))
        #expect(await sent(mock).filter { $0 != "ID;" } == ["NB$;", "NB$0;", "NB$041;"])

        try await k4.selectVFO(.a)
        await mock.reset()
        await mock.setResponse(for: Self.ascii("NB;"), response: Self.ascii("NB1;"))
        #expect(try await k4.getNoiseBlanker() == .enabled())
        #expect(await sent(mock) == ["NB;"])
    }

    @Test func otherModelsHaveOneNoiseBlanker() async throws {
        let (mock, k3) = try await connect(.Elecraft.k3, options: Self.k3Options)
        try await k3.selectVFO(.b)
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID017;"))
        await mock.setResponse(for: Self.ascii("NB;"), response: Self.ascii("NB1;"))
        #expect(try await k3.getNoiseBlanker() == .enabled(level: 5))
        #expect(await sent(mock) == ["NB;"])
    }
}
