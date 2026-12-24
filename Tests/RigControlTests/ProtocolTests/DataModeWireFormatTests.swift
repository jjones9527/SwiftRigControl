import Foundation
import Testing
@testable import RigControl

/// DATA-mode wire format, one check per protocol family (v1.3.1).
///
/// MacWinlink field report: an FT-710 asked for `.dataUSB` (VARA HF /
/// ARDOP) went to RTTY-U, because the shared newcat table sent `MD09;`.
/// The tests build each radio from its catalog definition so they check
/// the wiring MacWinlink gets, not just the tables.
@Suite struct DataModeWireFormatTests {

    private static func ascii(_ s: String) -> Data { s.data(using: .ascii)! }

    private func sent(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites.map { String(data: $0, encoding: .ascii) ?? "" }
    }

    private func connect(_ definition: RadioDefinition) async throws -> (MockTransport, any CATProtocol) {
        let mock = MockTransport()
        let proto = definition.createProtocol(transport: mock)
        try await proto.connectAnsweringK2()
        await mock.reset()
        return (mock, proto)
    }

    // MARK: - Yaesu newcat

    /// Hamlib `newcat_mode_conv[]`, `newcat.c:10963-10980`.
    static let newcatCodes: [(Mode, String)] = [
        (.lsb, "1"), (.usb, "2"), (.cw, "3"), (.fm, "4"), (.am, "5"),
        (.rtty, "6"), (.cwR, "7"), (.dataLSB, "8"), (.rttyR, "9"),
        (.dataFM, "A"), (.fmN, "B"), (.dataUSB, "C"), (.amN, "D"),
        (.c4fm, "E"), (.dataFMN, "F"),
    ]

    @Test func ft710DataUSBSendsMD0C() async throws {
        let (mock, proto) = try await connect(RadioDefinition.Yaesu.ft710)
        try await proto.setMode(.dataUSB, vfo: .a)
        #expect(await sent(mock) == ["MD0C;"])
    }

    @Test func ft710ReadsMD0CAsDataUSB() async throws {
        let (mock, proto) = try await connect(RadioDefinition.Yaesu.ft710)
        await mock.setResponse(for: Self.ascii("MD0;"), response: Self.ascii("MD0C;"))
        #expect(try await proto.getMode(vfo: .a) == .dataUSB)
    }

    @Test func ft710RTTYUIsNotDataUSB() async throws {
        let (mock, proto) = try await connect(RadioDefinition.Yaesu.ft710)
        await mock.setResponse(for: Self.ascii("MD0;"), response: Self.ascii("MD09;"))
        #expect(try await proto.getMode(vfo: .a) == .rttyR)
    }

    @Test(arguments: newcatCodes)
    func ft710ModeTableMatchesHamlib(mode: Mode, code: String) async throws {
        let (mock, proto) = try await connect(RadioDefinition.Yaesu.ft710)
        try await proto.setMode(mode, vfo: .a)
        #expect(await sent(mock) == ["MD0\(code);"])

        await mock.setResponse(for: Self.ascii("MD0;"), response: Self.ascii("MD0\(code);"))
        #expect(try await proto.getMode(vfo: .a) == mode)
    }

    @Test(arguments: [
        RadioDefinition.Yaesu.ft991A, RadioDefinition.Yaesu.ftdx10,
        RadioDefinition.Yaesu.ftdx101D, RadioDefinition.Yaesu.ft450D,
    ])
    func sharedTableRadiosSendDataUAsC(definition: RadioDefinition) async throws {
        let (mock, proto) = try await connect(definition)
        try await proto.setMode(.dataUSB, vfo: .a)
        try await proto.setMode(.dataFM, vfo: .a)
        #expect(await sent(mock) == ["MD0C;", "MD0A;"], "\(definition.model)")
    }

    @Test func newcatTableHasNoDuplicateCodes() {
        let codes = YaesuCATProtocol.newcatModeCodeTable.values
        #expect(Set(codes).count == codes.count)
    }

    // MARK: - Kenwood (MD + DA, TS-590S/SG only)

    @Test func ts590SGDataUSBSendsMD2ThenDA1() async throws {
        let (mock, proto) = try await connect(RadioDefinition.Kenwood.ts590SG)
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID023;"))
        try await proto.setMode(.dataUSB, vfo: .a)
        #expect(await sent(mock) == ["MD2;", "ID;", "DA1;", "ID;"])
    }

    @Test func ts590SGReadsMD2PlusDA1AsDataUSB() async throws {
        let (mock, proto) = try await connect(RadioDefinition.Kenwood.ts590SG)
        await mock.setResponse(for: Self.ascii("MD;"), response: Self.ascii("MD2;"))
        await mock.setResponse(for: Self.ascii("DA;"), response: Self.ascii("DA1;"))
        #expect(try await proto.getMode(vfo: .a) == .dataUSB)
    }

    // MARK: - Elecraft K3 family (MD + DT)

    /// K3 packet modes select DATA before DT, because changing DT can
    /// recall the saved orientation, then confirm both (Hamlib e49e472
    /// k3_set_data_mode).
    @Test func k3DataUSBSelectsDataBeforeDTAndConfirms() async throws {
        let (mock, proto) = try await connect(RadioDefinition.Elecraft.k3)
        let id = Self.ascii("ID017;")
        await mock.setChunkedResponse([Self.ascii("MD2;"), id, Self.ascii("DT1;"), id, Self.ascii("DT0;"), Self.ascii("MD6;")])
        try await proto.setMode(.dataUSB, vfo: .a)
        #expect(await sent(mock) == ["MD;", "MD6;", "ID;", "DT;", "DT0;", "ID;", "DT;", "MD;"])
    }

    @Test func k3DataLSBSetsReverseAfterDT() async throws {
        let (mock, proto) = try await connect(RadioDefinition.Elecraft.k3)
        let id = Self.ascii("ID017;")
        await mock.setChunkedResponse([
            Self.ascii("MD2;"), id, Self.ascii("DT1;"), id, Self.ascii("DT0;"), Self.ascii("MD6;"), id, Self.ascii("MD9;"),
        ])
        try await proto.setMode(.dataLSB, vfo: .a)
        #expect(await sent(mock) == ["MD;", "MD6;", "ID;", "DT;", "DT0;", "ID;", "DT;", "MD;", "MD9;", "ID;", "MD;"])
    }

    @Test func k3DataModeRefusedOrientationThrows() async throws {
        let (mock, proto) = try await connect(RadioDefinition.Elecraft.k3)
        let id = Self.ascii("ID017;")
        // Already DATA, DT already DATA A, but MD9 does not take.
        await mock.setChunkedResponse([Self.ascii("MD6;"), Self.ascii("DT0;"), Self.ascii("MD6;"), id, Self.ascii("MD6;")])
        await #expect(throws: RigError.self) { try await proto.setMode(.dataLSB, vfo: .a) }
    }

    @Test(arguments: [(Mode.dataUSB, "MD6;", "DT0;"), (Mode.dataLSB, "MD9;", "DT0;")])
    func k3PacketModesReadBack(mode: Mode, md: String, dt: String) async throws {
        let (mock, proto) = try await connect(RadioDefinition.Elecraft.k3)
        await mock.setResponse(for: Self.ascii("MD;"), response: Self.ascii(md))
        await mock.setResponse(for: Self.ascii("DT;"), response: Self.ascii(dt))
        #expect(try await proto.getMode(vfo: .a) == mode)
    }

    /// Upstream e49e472: under DATA-REV the K3/K3S/K4 reverse the sideband
    /// for PSK D and AFSK A; KX2/KX3 keep the non-reversed reading.
    @Test(arguments: [
        (RadioDefinition.Elecraft.k3, "DT3;", Mode.dataLSB), (.Elecraft.k3, "DT1;", .dataUSB),
        (.Elecraft.kx3, "DT3;", .dataUSB), (.Elecraft.kx3, "DT1;", .dataLSB),
    ])
    func dataRevReadbackFollowsUpstreamOrientation(radio: RadioDefinition, dt: String, mode: Mode) async throws {
        let (mock, proto) = try await connect(radio)
        await mock.setResponse(for: Self.ascii("MD;"), response: Self.ascii("MD9;"))
        await mock.setResponse(for: Self.ascii("DT;"), response: Self.ascii(dt))
        #expect(try await proto.getMode(vfo: .a) == mode)
    }

    @Test(arguments: [
        (Mode.rtty, "MD6;", "DT2;"), (Mode.rttyR, "MD9;", "DT2;"),
    ])
    func k3DataModesRoundTrip(mode: Mode, md: String, dt: String) async throws {
        let (mock, proto) = try await connect(RadioDefinition.Elecraft.k3)
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID017;"))
        try await proto.setMode(mode, vfo: .a)
        #expect(await sent(mock) == [md, "ID;", dt, "ID;"])

        await mock.setResponse(for: Self.ascii("MD;"), response: Self.ascii(md))
        await mock.setResponse(for: Self.ascii("DT;"), response: Self.ascii(dt))
        #expect(try await proto.getMode(vfo: .a) == mode)
    }

    @Test func k3VoiceModeSendsNoDT() async throws {
        let (mock, proto) = try await connect(RadioDefinition.Elecraft.k3)
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID017;"))
        try await proto.setMode(.usb, vfo: .a)
        #expect(await sent(mock) == ["MD2;", "ID;"])
    }

    /// The KX3 is 15 W, which the `isK2` heuristic used through v1.3.1 took for a
    /// K2; it is K3 family and gets the K3 mode table.
    @Test func kx3UsesK3ModeTable() async throws {
        let (mock, proto) = try await connect(RadioDefinition.Elecraft.kx3)
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID017;"))
        try await proto.setMode(.dataUSB, vfo: .a)
        #expect(await sent(mock).filter { $0.hasPrefix("MD") || $0.hasPrefix("DT") }
                == ["MD6;", "DT0;"])
    }

    // MARK: - Elecraft K2 (own table, no DT)

    @Test func k2DataUSBSendsMD9() async throws {
        let (mock, proto) = try await connect(RadioDefinition.Elecraft.k2)
        try await proto.setMode(.dataUSB, vfo: .a)
        try await proto.setMode(.dataLSB, vfo: .a)
        #expect(await sent(mock) == ["MD9;", "MD6;"])
    }

    @Test func k2ReadsMD9AsDataUSB() async throws {
        let (mock, proto) = try await connect(RadioDefinition.Elecraft.k2)
        await mock.setResponse(for: Self.ascii("MD;"), response: Self.ascii("MD9;"))
        #expect(try await proto.getMode(vfo: .a) == .dataUSB)
    }

    @Test func k2RejectsRTTY() async throws {
        let (_, proto) = try await connect(RadioDefinition.Elecraft.k2)
        await #expect(throws: RigError.self) { try await proto.setMode(.rtty, vfo: .a) }
    }

    // MARK: - Icom CI-V (base mode + DATA flag), via the Xiegu G90

    @Test func g90DataUSBSendsUSBPlusDataFlag() async throws {
        let (mock, proto) = try await connect(RadioDefinition.Xiegu.g90)
        try await proto.setMode(.dataUSB, vfo: .a)
        let writes = await mock.recordedWrites
        #expect(writes.contains(Data([0xFE, 0xFE, 0x88, 0xE0, 0x06, 0x01, 0x01, 0xFD])))
        #expect(writes.last == Data([0xFE, 0xFE, 0x88, 0xE0, 0x1A, 0x06, 0x01, 0x01, 0xFD]))
    }
}
