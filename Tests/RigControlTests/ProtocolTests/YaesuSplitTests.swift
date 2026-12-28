import Foundation
import Testing
@testable import RigControl

/// Yaesu newcat split, per Hamlib `newcat_set_split_vfo` /
/// `newcat_get_split_vfo` (`newcat.c:2770-2950`): `ST` where the radio
/// has it (the FT-891 through `ft891.c:377-466`), otherwise the TX VFO
/// with `FT` (`newcat_set_tx_vfo`, `newcat.c:8248-8320`). Through v1.3.1
/// split threw on every radio without `ST`, so WSJT-X split failed on the
/// FT-991A, FT-891, FT-950 and FTDX-1200/3000/5000/9000.
@Suite struct YaesuSplitTests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    private func connect(_ radio: RadioDefinition, replies: [String: String] = [:]) async throws
        -> (MockTransport, YaesuCATProtocol)
    {
        let mock = MockTransport()
        let proto = try #require(radio.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await proto.connect()
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID0670;"))
        await mock.setResponse(for: Self.ascii("AI;"), response: Self.ascii("AI0;"))
        for (query, reply) in replies {
            await mock.setResponse(for: Self.ascii(query), response: Self.ascii(reply))
        }
        return (mock, proto)
    }

    private func sets(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites
            .map { String(decoding: $0, as: UTF8.self) }
            .filter { $0 != "ID;" && $0 != "AI;" }
    }

    /// FT2 / FT3 radios (newcat.c:8301-8307).
    @Test(arguments: [
        RadioDefinition.Yaesu.ft991A, .Yaesu.ft991, .Yaesu.ft950, .Yaesu.ft2000,
        .Yaesu.ftdx1200, .Yaesu.ftdx3000, .Yaesu.ftdx5000,
    ])
    func splitIsTheTXVFOWithFT23(radio: RadioDefinition) async throws {
        let (mock, proto) = try await connect(radio)
        try await proto.setSplit(true)
        try await proto.setSplit(false)
        #expect(await sets(mock) == ["FT3;", "FT2;"], "\(radio.fullName)")
    }

    @Test(arguments: [RadioDefinition.Yaesu.ftdx9000, .Yaesu.ft450, .Yaesu.ft450D])
    func splitIsTheTXVFOWithFT01(radio: RadioDefinition) async throws {
        let (mock, proto) = try await connect(radio)
        try await proto.setSplit(true)
        try await proto.setSplit(false)
        #expect(await sets(mock) == ["FT1;", "FT0;"], "\(radio.fullName)")
    }

    /// `selectVFO` selects the receive VFO with `VS`, as `newcat_set_vfo`
    /// (`newcat.c:1981-2125`) and `ftx1_set_vfo` (`ftx1_vfo.c:70`); it sent
    /// the `FT` transmit VFO (`FT1;` / `FT3;`) through wave 6.
    @Test(arguments: [
        RadioDefinition.Yaesu.ftdx9000, .Yaesu.ft450, .Yaesu.ft450D, .Yaesu.ft950, .Yaesu.ft2000,
        .Yaesu.ftdx1200, .Yaesu.ftdx3000, .Yaesu.ftdx5000, .Yaesu.ftdx10, .Yaesu.ftdx101D,
        .Yaesu.ftdx101MP, .Yaesu.ft710, .Yaesu.ftx1,
    ])
    func selectVFOSendsVS(radio: RadioDefinition) async throws {
        let (mock, proto) = try await connect(radio)
        try await proto.selectVFO(radio.model.hasPrefix("FTDX-101") || radio.model == "FTX-1" ? .sub : .b)
        try await proto.selectVFO(radio.model.hasPrefix("FTDX-101") || radio.model == "FTX-1" ? .main : .a)
        #expect(await sets(mock).filter { !$0.hasPrefix("SV") } == ["VS1;", "VS0;"], "\(radio.fullName)")
    }

    /// FT-991 / FT-991A: `ft991_set_vfo` sends nothing (`ft991.c:1230-1234`).
    @Test(arguments: [RadioDefinition.Yaesu.ft991, .Yaesu.ft991A])
    func ft991SelectVFOSendsNothing(radio: RadioDefinition) async throws {
        let (mock, proto) = try await connect(radio)
        try await proto.selectVFO(.b)
        #expect(await sets(mock).isEmpty)
    }

    /// FT-891: no `set_vfo` in Hamlib's caps, so `V` is refused.
    @Test func ft891SelectVFOIsRefused() async throws {
        let (mock, proto) = try await connect(.Yaesu.ft891)
        await #expect(throws: RigError.self) { try await proto.selectVFO(.b) }
        #expect(await sets(mock).isEmpty)
    }

    /// `rig_open` reads `VS;` through `get_vfo` (`rig.c:2179-2183`), so an
    /// untargeted request after connect addresses the selected receiver.
    @Test func connectReadsTheSelectedVFO() async throws {
        let rig = try RigController(radio: .Yaesu.ftdx101D, connection: .mock)
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.setResponse(for: Self.ascii("VS;"), response: Self.ascii("VS1;"))
        try await rig.connect()
        #expect(await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.contains("VS;"))
        #expect(await rig.lastSelectedVFO() == .sub)
    }

    /// The ROADMAP case: rigctld `V Sub` on the FTDX-101D moves the receive
    /// side (`VS1;`), not TX (`FT3;`).
    @Test func bridgeVSubSelectsTheSubReceiver() async throws {
        let rig = try RigController(radio: .Yaesu.ftdx101D, connection: .mock)
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.setResponse(for: Self.ascii("VS;"), response: Self.ascii("VS0;"))
        try await rig.connect()
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID0681;"))
        let handler = RigctldCommandHandler(rigController: rig)
        let response = await handler.handle(try RigctldCommandParser().parse("V Sub"))
        #expect(response.returnCode == .ok)
        let writes = await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
        #expect(writes.contains("VS1;") && !writes.contains("FT3;"))
    }

    /// The FT-991 has no `VS`, so connect reads nothing and keeps VFO A.
    @Test func ft991ConnectDoesNotReadVS() async throws {
        let rig = try RigController(radio: .Yaesu.ft991A, connection: .mock)
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        try await rig.connect()
        #expect(!(await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.contains("VS;")))
        #expect(await rig.lastSelectedVFO() == .a)
    }

    @Test func splitReadsTheTXVFO() async throws {
        let (_, proto) = try await connect(.Yaesu.ft991A, replies: ["FT;": "FT1;"])
        #expect(try await proto.getSplit() == true)
        let (_, off) = try await connect(.Yaesu.ft991A, replies: ["FT;": "FT0;"])
        #expect(try await off.getSplit() == false)
    }

    @Test func rigctldSplitReadReportsYaesuTransmitVFO() async throws {
        let rig = try RigController(radio: .Yaesu.ft991A, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Self.ascii("FT;"), response: Self.ascii("FT3;"))

        let response = await RigctldCommandHandler(rigController: rig)
            .handle(.getSplitVFO)

        #expect(response.returnCode == .ok)
        #expect(response.formatDefault() == "1\nVFOB\n")
    }

    @Test func rigctldSplitReadUsesActualTransmitSelection() async throws {
        let rig = try RigController(radio: .Yaesu.ft710, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Self.ascii("VS;"), response: Self.ascii("VS0;"))
        await mock.setResponse(for: Self.ascii("FT;"), response: Self.ascii("FT1;"))
        await mock.setResponse(for: Self.ascii("ST;"), response: Self.ascii("ST0;"))

        let response = await RigctldCommandHandler(rigController: rig)
            .handle(.getSplitVFO)

        #expect(response.returnCode == .ok)
        #expect(response.formatDefault() == "0\nVFOB\n")
    }

    @Test func ft891UsesST() async throws {
        let (mock, proto) = try await connect(.Yaesu.ft891, replies: ["ST;": "ST2;"])
        try await proto.setSplit(true)
        #expect(await sets(mock) == ["ST1;"])
        // ST2 is split + 5 kHz (ft891.c:466).
        #expect(try await proto.getSplit() == true)
    }

    /// FTDX-3000 has VS but no per-VFO MD target (newcat.c:595), so split
    /// mode switches receive to B and must switch back, even on failure.
    @Test func splitModeSwitchesReceiveAndRestoresOnSuccess() async throws {
        let (mock, proto) = try await connect(.Yaesu.ftdx3000, replies: ["VS;": "VS0;"])
        try await proto.setSplitMode(.usb)
        let sent = await sets(mock)
        #expect(sent.first == "VS;")
        #expect(sent[1] == "VS1;")
        #expect(sent.last == "VS0;")
    }

    @Test func splitModeReadRestoresReceiveAfterMalformedReply() async throws {
        let (mock, proto) = try await connect(.Yaesu.ftdx3000, replies: ["VS;": "VS0;", "MD0;": "MD0Z;"])
        await #expect(throws: (any Error).self) { _ = try await proto.getSplitMode() }
        let sent = await sets(mock)
        #expect(sent.contains("VS1;"))
        #expect(sent.last == "VS0;")
    }

    /// `x` stays refused on the FT-991A; `X` copies A to B as Hamlib does
    /// (RigctldAssistedSplitModeTests).
    @Test
    func rigctldRejectsUntargetableSplitModeRead() async throws {
        let radio = RadioDefinition.Yaesu.ft991A
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        let get = await handler.handle(.getSplitMode)
        #expect(get.returnCode == .notSupported)
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func rigctldTargetsSplitModeOnFT710() async throws {
        let rig = try RigController(radio: .Yaesu.ft710, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let response = await RigctldCommandHandler(rigController: rig)
            .handle(.setSplitMode(mode: "USB", passband: nil))
        #expect(response.returnCode == .ok)
        // Split on first (RigctldCommandHandler+SplitRouting).
        #expect(await mock.recordedWrites == [Self.ascii("ST1;"), Self.ascii("MD12;")])
    }

    @Test func rigctldRejectsSplitModeReplyForWrongVFO() async throws {
        let rig = try RigController(radio: .Yaesu.ft710, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Self.ascii("MD1;"), response: Self.ascii("MD02;"))
        let response = await RigctldCommandHandler(rigController: rig).handle(.getSplitMode)
        #expect(response.returnCode != .ok)
        #expect(await mock.recordedWrites == [Self.ascii("MD1;")])
    }

    @Test func rigctldSplitWorksOnTheFT991A() async throws {
        let rig = try RigController(radio: .Yaesu.ft991A, connection: .mock)
        try await rig.connect()
        let mock = await rig.rawProtocol.transport as! MockSerialTransport
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID0670;"))
        let response = await RigctldCommandHandler(rigController: rig).handle(.setSplitVFO(enabled: true, txVFO: "VFOB"))
        #expect(response.returnCode == .ok)
        #expect(await mock.recordedWrites.first == Self.ascii("FT3;"))
    }
}
