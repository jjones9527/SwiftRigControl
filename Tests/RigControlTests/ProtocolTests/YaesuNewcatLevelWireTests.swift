import Foundation
import Testing
@testable import RigControl

/// Newcat level / function wire bytes, checked against what Hamlib sends
/// for the same models (found by Scripts/hamlib-diff-audit.py and
/// confirmed in `rigs/yaesu/newcat.c`).
@Suite struct YaesuNewcatLevelWireTests {

    private static func ascii(_ s: String) -> Data { s.data(using: .ascii)! }

    private func sent(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites.map { String(data: $0, encoding: .ascii) ?? "" }
    }

    private func connect(_ definition: RadioDefinition) async throws -> (MockTransport, YaesuCATProtocol) {
        let mock = MockTransport()
        let proto = try #require(definition.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await proto.connect()
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID0800;"))
        return (mock, proto)
    }

    @Test func noiseBlanker2ReadbackDistinguishesModes() async throws {
        let (mock, radio) = try await connect(.Yaesu.ft950)
        try await radio.setFunction(.noiseBlanker2, enabled: true)
        try await radio.setFunction(.noiseBlanker2, enabled: false)
        for (reply, expected) in [("NB00;", false), ("NB01;", false), ("NB02;", true)] {
            await mock.setResponse(for: Self.ascii("NB0;"), response: Self.ascii(reply))
            #expect(try await radio.getFunction(.noiseBlanker2) == expected)
        }
        for reply in ["NB03;", "NB12;", "NB0;", "NB002;"] {
            await mock.setResponse(for: Self.ascii("NB0;"), response: Self.ascii(reply))
            await #expect(throws: RigError.invalidResponse) { try await radio.getFunction(.noiseBlanker2) }
        }
        #expect(await sent(mock) == ["NB02;", "ID;", "NB00;", "ID;", "NB0;", "NB0;", "NB0;", "NB0;", "NB0;", "NB0;", "NB0;"])
    }

    @Test func rigctldNoiseBlankerBitsDistinguishBothModes() async throws {
        let rig = try RigController(radio: .Yaesu.ft950, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? YaesuCATProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        for (wire, nb, nb2) in [("NB00;", "0\n", "0\n"), ("NB01;", "1\n", "0\n"), ("NB02;", "0\n", "1\n")] {
            await mock.setResponse(for: Self.ascii("NB0;"), response: Self.ascii(wire))
            #expect(await handler.handle(.getFunc(name: "NB")).formatDefault() == nb)
            #expect(await handler.handle(.getFunc(name: "NB2")).formatDefault() == nb2)
        }
        #expect(try await radio.getNoiseBlanker() == .enabled(level: nil))
        await mock.setResponse(for: Self.ascii("NB0;"), response: Self.ascii("NB03;"))
        #expect(await handler.handle(.getFunc(name: "NB")).returnCode != .ok)
    }

    @Test func ft991APFUsesModelSpecificFrames() async throws {
        for definition in [RadioDefinition.Yaesu.ft991, .Yaesu.ft991A] {
            let (mock, radio) = try await connect(definition)
            #expect(definition.capabilities.supportedFunctions.contains(.audioPeakFilter))
            try await radio.setFunction(.audioPeakFilter, enabled: true)
            try await radio.setFunction(.audioPeakFilter, enabled: false)
            await mock.setResponse(for: Self.ascii("CO02;"), response: Self.ascii("CO020001;"))
            #expect(try await radio.getFunction(.audioPeakFilter))
            await mock.setResponse(for: Self.ascii("CO02;"), response: Self.ascii("CO020000;"))
            #expect(try await !radio.getFunction(.audioPeakFilter))
            await mock.setResponse(for: Self.ascii("CO02;"), response: Self.ascii("CO02X001;"))
            await #expect(throws: RigError.invalidResponse) { try await radio.getFunction(.audioPeakFilter) }
            #expect(await sent(mock) == ["CO020001;", "ID;", "CO020000;", "ID;", "CO02;", "CO02;", "CO02;"])
        }
        let (mock, other) = try await connect(.Yaesu.ft450D)
        await #expect(throws: RigError.self) { try await other.setFunction(.audioPeakFilter, enabled: true) }
        #expect(await sent(mock).isEmpty)
    }

    @Test func otherNewcatAPFModelsUseTheirOwnFrames() async throws {
        let models: [(RadioDefinition, String, String)] = [
            (.Yaesu.ftdx10, "CO02", "0001"), (.Yaesu.ft710, "CO02", "0001"),
            (.Yaesu.ft891, "CO02", "0001"), (.Yaesu.ftdx101D, "CO02", "0001"),
            (.Yaesu.ftdx101MP, "CO02", "0001"), (.Yaesu.ftx1, "CO02", "0001"), (.Yaesu.ft2000, "CO00", "02"),
            (.Yaesu.ftdx3000, "CO00", "02"), (.Yaesu.ftdx1200, "CO00", "02"),
            (.Yaesu.ftdx5000, "CO00", "02"),
        ]
        for (definition, prefix, on) in models {
            let (mock, radio) = try await connect(definition)
            let off = String(repeating: "0", count: on.count)
            #expect(definition.capabilities.supportedFunctions.contains(.audioPeakFilter))
            try await radio.setFunction(.audioPeakFilter, enabled: true)
            try await radio.setFunction(.audioPeakFilter, enabled: false)
            await mock.setResponse(for: Self.ascii("\(prefix);"), response: Self.ascii("\(prefix)\(on);"))
            #expect(try await radio.getFunction(.audioPeakFilter))
            await mock.setResponse(for: Self.ascii("\(prefix);"), response: Self.ascii("\(prefix)\(off);"))
            #expect(try await !radio.getFunction(.audioPeakFilter))
            await mock.setResponse(for: Self.ascii("\(prefix);"), response: Self.ascii("CO99\(on);"))
            await #expect(throws: RigError.invalidResponse) { try await radio.getFunction(.audioPeakFilter) }
            #expect(await sent(mock) == ["\(prefix)\(on);", "ID;", "\(prefix)\(off);", "ID;", "\(prefix);", "\(prefix);", "\(prefix);"])
        }
    }

    @Test func ftx1APFAndNotchLevelsUseDistinctCommands() async throws {
        let (mock, radio) = try await connect(.Yaesu.ftx1)
        #expect(await radio.readableHamlibLevels(model: "Yaesu FTX-1").contains(.audioPeakFilter))
        try await radio.setHamlibLevel(.audioPeakFilter, value: 0.5, model: "Yaesu FTX-1")
        try await radio.setHamlibLevel(.notchFrequency, value: 1000, model: "Yaesu FTX-1")
        await mock.setResponse(for: Self.ascii("CO03;"), response: Self.ascii("CO030025;"))
        await mock.setResponse(for: Self.ascii("BP01;"), response: Self.ascii("BP01100;"))
        #expect(try await radio.hamlibLevel(.audioPeakFilter, model: "Yaesu FTX-1") == 0.5)
        #expect(try await radio.hamlibLevel(.notchFrequency, model: "Yaesu FTX-1") == 1000)
        await mock.setResponse(for: Self.ascii("CO03;"), response: Self.ascii("CO030051;"))
        await #expect(throws: RigError.invalidResponse) { try await radio.hamlibLevel(.audioPeakFilter, model: "Yaesu FTX-1") }
        #expect(await sent(mock) == ["CO030025;", "ID;", "BP01100;", "ID;", "CO03;", "BP01;", "CO03;"])
    }

    @Test func ftx1VOXDelayAndAntiVOXUseDedicatedScales() async throws {
        let (mock, radio) = try await connect(.Yaesu.ftx1)
        try await radio.setHamlibLevel(.voxDelay, value: 5, model: "Yaesu FTX-1")
        try await radio.setHamlibLevel(.antiVOX, value: 0.42, model: "Yaesu FTX-1")
        await mock.setResponse(for: Self.ascii("VD;"), response: Self.ascii("VD08;"))
        await mock.setResponse(for: Self.ascii("AO;"), response: Self.ascii("AO042;"))
        #expect(try await radio.hamlibLevel(.voxDelay, model: "Yaesu FTX-1") == 5)
        #expect(try await radio.hamlibLevel(.antiVOX, model: "Yaesu FTX-1") == 0.42)
        await mock.setResponse(for: Self.ascii("VD;"), response: Self.ascii("VD34;"))
        await #expect(throws: RigError.invalidResponse) { try await radio.hamlibLevel(.voxDelay, model: "Yaesu FTX-1") }
        #expect(await sent(mock) == ["VD08;", "ID;", "AO042;", "ID;", "VD;", "AO;", "VD;"])
    }

    @Test func ftx1IFShiftUsesSignedMainReceiverFrame() async throws {
        let (mock, radio) = try await connect(.Yaesu.ftx1)
        try await radio.setHamlibLevel(.ifShift, value: -250, model: "Yaesu FTX-1")
        try await radio.setHamlibLevel(.ifShift, value: 0, model: "Yaesu FTX-1")
        await mock.setResponse(for: Self.ascii("IS0;"), response: Self.ascii("IS01-0250;"))
        #expect(try await radio.hamlibLevel(.ifShift, model: "Yaesu FTX-1") == -250)
        await mock.setResponse(for: Self.ascii("IS0;"), response: Self.ascii("IS11-0250;"))
        await #expect(throws: RigError.invalidResponse) { try await radio.hamlibLevel(.ifShift, model: "Yaesu FTX-1") }
        #expect(await sent(mock) == ["IS01-0250;", "ID;", "IS00+0000;", "ID;", "IS0;", "IS0;"])
    }

    @Test func ftx1BreakInMeterAndBandControl() async throws {
        let (mock, radio) = try await connect(.Yaesu.ftx1)
        await mock.setResponse(for: Self.ascii("KS;"), response: Self.ascii("KS020;"))
        try await radio.setHamlibLevel(.breakInDelay, value: 100, model: "Yaesu FTX-1")
        await mock.setResponse(for: Self.ascii("SD;"), response: Self.ascii("SD09;"))
        #expect(try await radio.hamlibLevel(.breakInDelay, model: "Yaesu FTX-1") == 100)
        await mock.setResponse(for: Self.ascii("MS;"), response: Self.ascii("MS35;"))
        try await radio.setHamlibLevel(.meter, value: 4, model: "Yaesu FTX-1")
        #expect(try await radio.hamlibLevel(.meter, model: "Yaesu FTX-1") == 64)
        try await radio.setHamlibLevel(.bandSelect, value: 15, model: "Yaesu FTX-1")
        await mock.setResponse(for: Self.ascii("FA;"), response: Self.ascii("FA144500000;"))
        #expect(try await radio.hamlibLevel(.bandSelect, model: "Yaesu FTX-1") == 15)
        await mock.setResponse(for: Self.ascii("MS;"), response: Self.ascii("MS3X;"))
        await #expect(throws: RigError.invalidResponse) { try await radio.setHamlibLevel(.meter, value: 4, model: "Yaesu FTX-1") }
        #expect(await sent(mock) == ["KS;", "SD09;", "ID;", "SD;", "KS;", "MS;", "MS25;", "ID;", "MS;", "BS013;", "ID;", "FA;", "MS;"])
    }

    @Test func apfQuestionMarkIsRejectedWithoutResending() async throws {
        let (mock, radio) = try await connect(.Yaesu.ft710)
        await mock.setChunkedResponse([Self.ascii("?;"), Self.ascii("ID0800;")])
        await #expect(throws: RigError.self) { try await radio.setFunction(.audioPeakFilter, enabled: true) }
        #expect(await sent(mock) == ["CO020001;", "ID;"])
        #expect(await mock.chunkedResponse.isEmpty)
    }

    // MARK: - Queries carry the receiver digit (newcat.c:5061, 5189, 6646-6680)

    @Test func agcQueryIsGT0() async throws {
        let (mock, ft710) = try await connect(.Yaesu.ft710)
        await mock.setResponse(for: Self.ascii("GT0;"), response: Self.ascii("GT03;"))
        #expect(try await ft710.getAGC() == .slow)
        #expect(await sent(mock) == ["GT0;"])
    }

    @Test func attenuatorQueryIsRA0() async throws {
        let (mock, ft710) = try await connect(.Yaesu.ft710)
        await mock.setResponse(for: Self.ascii("RA0;"), response: Self.ascii("RA02;"))
        #expect(try await ft710.getAttenuator() == 12)
        #expect(await sent(mock) == ["RA0;"])
    }

    // MARK: - Attenuator indexes the model's list (newcat.c:4492-4533)

    @Test func attenuatorCodeFollowsEachRadiosStepList() async throws {
        let (mock710, ft710) = try await connect(.Yaesu.ft710)        // 6 / 12 / 18
        try await ft710.setAttenuator(12)
        try await ft710.setAttenuator(18)
        #expect(await sent(mock710) == ["RA02;", "ID;", "RA03;", "ID;"])

        let (mock991, ft991A) = try await connect(.Yaesu.ft991A)      // 12 only
        try await ft991A.setAttenuator(12)
        try await ft991A.setAttenuator(0)
        #expect(await sent(mock991) == ["RA01;", "ID;", "RA00;", "ID;"])
        await #expect(throws: RigError.self) { try await ft991A.setAttenuator(6) }

        await mock991.setResponse(for: Self.ascii("RA0;"), response: Self.ascii("RA01;"))
        #expect(try await ft991A.getAttenuator() == 12)

        let (mock450, ft450D) = try await connect(.Yaesu.ft450D)      // 20 only
        try await ft450D.setAttenuator(20)
        #expect(await sent(mock450) == ["RA01;", "ID;"])
    }

    // MARK: - Squelch / RF gain scales (Hamlib level_gran steps)

    @Test func squelchScalesToZeroToHundredRadios() async throws {
        let (mock, ft710) = try await connect(.Yaesu.ft710)
        try await ft710.setSquelch(77)          // 30% of 255
        #expect(await sent(mock) == ["SQ0030;", "ID;"])
        await mock.setResponse(for: Self.ascii("SQ0;"), response: Self.ascii("SQ0030;"))
        #expect(try await ft710.getSquelch() == 77)
    }

    @Test func squelchStaysZeroTo255OnOlderRadios() async throws {
        let (mock, ft450D) = try await connect(.Yaesu.ft450D)
        try await ft450D.setSquelch(77)
        #expect(await sent(mock) == ["SQ0077;", "ID;"])
    }

    @Test func ft891RFGainIsZeroToThirty() async throws {
        let (mock, ft891) = try await connect(.Yaesu.ft891)
        try await ft891.setRFGain(255)
        try await ft891.setRFGain(128)
        #expect(await sent(mock) == ["RG0030;", "ID;", "RG0015;", "ID;"])
        await mock.setResponse(for: Self.ascii("RG0;"), response: Self.ascii("RG0030;"))
        #expect(try await ft891.getRFGain() == 255)
    }

    // MARK: - NB / NR (newcat.c:6258-6330, RL level 4549-4590)

    @Test func noiseBlankerSetsAndReadsWithReceiverDigit() async throws {
        let (mock, ft710) = try await connect(.Yaesu.ft710)
        try await ft710.setNoiseBlanker(.enabled(level: nil))
        try await ft710.setNoiseBlanker(.off)
        #expect(await sent(mock) == ["NB01;", "ID;", "NB00;", "ID;"])
        await mock.setResponse(for: Self.ascii("NB0;"), response: Self.ascii("NB01;"))
        #expect(try await ft710.getNoiseBlanker() == .enabled(level: nil))
    }

    @Test func noiseReductionSetsStateThenLevel() async throws {
        let (mock, ft710) = try await connect(.Yaesu.ft710)
        try await ft710.setNoiseReduction(.enabled(level: 128))
        try await ft710.setNoiseReduction(.off)
        #expect(await sent(mock) == ["NR01;", "ID;", "RL008;", "ID;", "NR00;", "ID;"])
    }

    @Test func noiseReductionReadsStateAndLevel() async throws {
        let (mock, ft710) = try await connect(.Yaesu.ft710)
        await mock.setResponse(for: Self.ascii("NR0;"), response: Self.ascii("NR01;"))
        await mock.setResponse(for: Self.ascii("RL0;"), response: Self.ascii("RL015;"))
        #expect(try await ft710.getNoiseReduction() == .enabled(level: 255))
        #expect(await sent(mock) == ["NR0;", "RL0;"])
    }

    @Test func ft450NoiseReductionLevelTopsOutAtEleven() async throws {
        let (mock, ft450D) = try await connect(.Yaesu.ft450D)
        try await ft450D.setNoiseReduction(.enabled(level: 255))
        #expect(await sent(mock) == ["NR01;", "ID;", "RL011;", "ID;"])
    }

    // MARK: - Frequency read width (newcat_get_freq reads every digit)

    @Test func frequencyReadAcceptsAnyDigitWidth() async throws {
        let (mock, ft710) = try await connect(.Yaesu.ft710)
        await mock.setResponse(for: Self.ascii("FA;"), response: Self.ascii("FA07074100;"))
        #expect(try await ft710.getFrequency(vfo: .a) == 7_074_100)
        await mock.setResponse(for: Self.ascii("FA;"), response: Self.ascii("FA014074000;"))
        #expect(try await ft710.getFrequency(vfo: .a) == 14_074_000)
        await mock.setResponse(for: Self.ascii("FA;"), response: Self.ascii("FA01407X000;"))
        await #expect(throws: RigError.self) { try await ft710.getFrequency(vfo: .a) }
    }

    // MARK: - Quirks modifiers keep every field

    @Test func modifiersPreserveOtherFields() {
        let ftx1 = YaesuCATProtocol.Quirks.ftx1.withTargetableMode(false).withVerifyCommand("AI")
        #expect(ftx1.usesFTX1ClarifierCommands)
        #expect(!ftx1.hasTargetableMode)
        #expect(ftx1.verifyCommand == "AI")
        let scaled = ftx1.withLevelScales(squelchMax: 100)
        #expect(scaled.squelchMax == 100)
        #expect(scaled.usesFTX1ClarifierCommands)
        #expect(scaled.attenuatorSteps == [6, 12, 18])
    }

    // MARK: - S-meter (newcat.c:5304-5316, per-model .str_cal)

    @Test func sMeterReadsSM0AndCalibratesPerModel() async throws {
        let (mock, ft710) = try await connect(.Yaesu.ft710)
        for (reply, dB) in [("SM0000;", -54), ("SM0095;", -12), ("SM0130;", 0), ("SM0172;", 20), ("SM0255;", 60)] {
            await mock.setResponse(for: Self.ascii("SM0;"), response: Self.ascii(reply))
            let strength = try await ft710.getSignalStrength()
            #expect(strength.calibratedDBRelativeToS9 == dB, "\(reply)")
        }
        #expect(await sent(mock).allSatisfy { $0 == "SM0;" })

        let (mock101, ftdx101) = try await connect(.Yaesu.ftdx101D)    // S9 at 160
        await mock101.setResponse(for: Self.ascii("SM0;"), response: Self.ascii("SM0160;"))
        #expect(try await ftdx101.getSignalStrength().calibratedDBRelativeToS9 == 0)

        let (mock10, ftdx10) = try await connect(.Yaesu.ftdx10)        // Hamlib default table
        await mock10.setResponse(for: Self.ascii("SM0;"), response: Self.ascii("SM0105;"))
        let s9minus = try await ftdx10.getSignalStrength()
        #expect(s9minus.calibratedDBRelativeToS9 == -9)
        #expect(s9minus.sUnits == 7)
    }

    // MARK: - FT-710 clarifier (ft710.c:281-284, newcat.c:11236-11290)

    @Test func ft710RITUsesCFClarifierCommands() async throws {
        let (mock, ft710) = try await connect(.Yaesu.ft710)
        await mock.setResponse(for: Self.ascii("CF000;"), response: Self.ascii("CF00000000;"))
        try await ft710.setRIT(RITXITState(enabled: true, offset: 500))
        #expect(await sent(mock) == ["CF000;", "CF00010000;", "ID;", "CF001+0500;", "ID;"])
    }
}
