import Foundation
import Testing
@testable import RigControl

/// Yaesu newcat Hamlib-unit levels (newcat_set_level / newcat_get_level,
/// Hamlib 49d0aeb). Writes match Hamlib on 11 models via hamlib-set-matrix.py.
@Suite struct YaesuHamlibLevelTests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    private func make(_ radio: RadioDefinition, id: String) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID\(id);"))
        return (rig, mock)
    }

    private func sets(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
    }

    @Test(arguments: [
        (HamlibLevel.voxDelay, 5.0, "VD08;"), (.voxDelay, 15, "VD18;"), (.antiVOX, 0.5, "AV050;"),
        (.notchFrequency, 1000, "BP01100;"), (.meter, 1, "MS30;"), (.ifShift, 100, "IS00+0100;"),
        (.bandSelect, 5, "BS05;"),
    ])
    func ftdx10Writes(level: HamlibLevel, value: Double, wire: String) async throws {
        let (rig, mock) = try await make(.Yaesu.ftdx10, id: "0761")
        try await rig.setLevel(level, value: value)
        #expect(await sets(mock) == [wire])
    }

    @Test(arguments: [
        (HamlibLevel.voxDelay, 5.0, "VD0500;"), (.antiVOX, 0.5, "EX145050;"), (.meter, 32, "MS2;"),
        (.ifShift, -100, "IS0-0100;"),
    ])
    func ft991AWrites(level: HamlibLevel, value: Double, wire: String) async throws {
        let (rig, mock) = try await make(.Yaesu.ft991A, id: "0670")
        try await rig.setLevel(level, value: value)
        #expect(await sets(mock) == [wire])
    }

    @Test func ft991AVoxDelayClampsToDocumentedMaximum() async throws {
        let (rig, mock) = try await make(.Yaesu.ft991A, id: "0670")
        try await rig.setLevel(.voxDelay, value: 100)
        #expect(await sets(mock) == ["VD3000;"])
    }

    @Test(arguments: [(RadioDefinition.Yaesu.ft991A, "SD0400;", "SD0400;"), (.Yaesu.ftx1, "SD07;", "SD07;")])
    func millisecondBreakInDelayDoesNotQueryKeyerSpeed(radio: RadioDefinition, set: String, reply: String) async throws {
        let (rig, mock) = try await make(radio, id: "0670")
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setLevel(name: "BKIN_DLYMS", value: "400")).returnCode == .ok)
        await mock.setResponse(for: Self.ascii("SD;"), response: Self.ascii(reply))
        #expect(await handler.handle(.getLevel(name: "BKIN_DLYMS")).formatDefault() == "400\n")
        #expect(await sets(mock) == [set, "SD;"])
        let masks = await handler.hamlibLevelMasks()
        #expect(masks.get & (UInt64(1) << 25) != 0 && masks.set & (UInt64(1) << 25) != 0)
    }

    @Test func rangesRejectBeforeIOAsHamlibCheckLevelParamDoes() async throws {
        let (rig, mock) = try await make(.Yaesu.ft991A, id: "0670")
        for (level, value) in [(HamlibLevel.voxDelay, 2.0), (.notchFrequency, 5000), (.ifShift, -2000), (.breakInDelay, 10)] {
            await #expect(throws: RigError.self) { try await rig.setLevel(level, value: value) }
        }
        #expect(await sets(mock).isEmpty)
    }

    @Test func breakInDelayUsesTheKeySpeed() async throws {
        let (rig, mock) = try await make(.Yaesu.ft991A, id: "0670")
        // 20 WPM: one dot = 60 ms; 50 tenths of dots = 300 ms.
        await mock.setResponse(for: Self.ascii("KS;"), response: Self.ascii("KS020;"))
        try await rig.setLevel(.breakInDelay, value: 50)
        #expect(await sets(mock) == ["KS;", "SD0300;"])
        await mock.setResponse(for: Self.ascii("SD;"), response: Self.ascii("SD0300;"))
        #expect(try await rig.level(.breakInDelay) == 50)
    }

    @Test func readbacksDecodeHamlibUnits() async throws {
        let (rig, mock) = try await make(.Yaesu.ftdx10, id: "0761")
        await mock.setResponse(for: Self.ascii("VD;"), response: Self.ascii("VD08;"))
        #expect(try await rig.level(.voxDelay) == 5)
        await mock.setResponse(for: Self.ascii("BP01;"), response: Self.ascii("BP01100;"))
        #expect(try await rig.level(.notchFrequency) == 1000)
        await mock.setResponse(for: Self.ascii("IS0;"), response: Self.ascii("IS00-0240;"))
        #expect(try await rig.level(.ifShift) == -240)
        await mock.setResponse(for: Self.ascii("MS;"), response: Self.ascii("MS30;"))
        #expect(try await rig.level(.meter) == 1)
    }

    @Test func ft991AReadsAntiVOXFromItsGetMenu() async throws {
        let (rig, mock) = try await make(.Yaesu.ft991A, id: "0670")
        await mock.setResponse(for: Self.ascii("EX147;"), response: Self.ascii("EX147040;"))
        #expect(try await rig.level(.antiVOX) == 0.4)
        // Hamlib's ms getter divides by 10; we use its setter's scale.
        await mock.setResponse(for: Self.ascii("VD;"), response: Self.ascii("VD0500;"))
        #expect(try await rig.level(.voxDelay) == 5)
    }

    @Test func ft991AXITDistinguishesTimeoutFromMalformedReply() async throws {
        let (rig, mock) = try await make(.Yaesu.ft991A, id: "0670")
        let radio = try #require(await rig.rawProtocol as? YaesuCATProtocol)
        await mock.setResponse(for: Self.ascii("XT;"), response: Self.ascii("XT1;"))
        await mock.setResponse(for: Self.ascii("IF;"), response: Self.ascii("IF001014074000-0450101000;"))
        // The shared clarifier offset comes from `IF` (`newcat_get_xit`).
        #expect(try await radio.getXIT() == RITXITState(enabled: true, offset: -450))
        await mock.setResponse(for: Self.ascii("XT;"), response: Self.ascii("XT2;"))
        await #expect(throws: RigError.invalidResponse) { try await radio.getXIT() }
        await mock.setShouldThrowOnRead(true)
        await #expect(throws: RigError.timeout) { try await radio.getXIT() }
    }

    /// XIT shares the clarifier offset; it used to be dropped.
    @Test func ft991AXITWritesTheOffsetAfterTheSwitch() async throws {
        let (rig, mock) = try await make(.Yaesu.ft991A, id: "0670")
        try await rig.setXIT(RITXITState(enabled: true, offset: 300))
        try await rig.setXIT(RITXITState(enabled: false, offset: -20))
        try await rig.setXIT(.disabled)
        let sets = await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
        #expect(sets == ["XT1;", "RC;", "RU0300;", "XT0;", "RC;", "RD0020;", "XT0;", "RC;"])
    }

    @Test func ft950RejectsThePowerMeterInsteadOfAnSilentSuccess() async throws {
        let (rig, mock) = try await make(.Yaesu.ft950, id: "0310")
        await #expect(throws: RigError.self) { try await rig.setLevel(.meter, value: 32) }
        #expect(await sets(mock).isEmpty)
    }
}
