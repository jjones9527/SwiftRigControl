import Foundation
import Testing
@testable import RigControl

/// TONE/TSQL/LOCK/VOX on the Kenwood handheld and mobile families, Orion
/// LOCK and Yaesu CT0 tone functions, ported from Hamlib 49d0aeb.
@Suite struct HandheldFunctionTests {

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }
    // Field 5 = tone flag, 6 = ct flag (tmd710_fo, thd72 items 22/24).
    private let classic = "FO 1,0435000000,1,2,1,0,0,1,08,09,002,00600000,0"
    private let modern = "FO 0,0435000000,0000600000,A,B,4,0,2,0,0,1,1,1,2,08,09,002,3,CQCQCQ  ,1,42"

    @Test func pegasusLevelsWriteBinaryAndReturnLocalValues() async throws {
        let rig = try RigController(radio: .TenTec.pegasus, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecLegacyProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setLevel(name: "AF", value: "0.5")).returnCode == .ok)
        #expect(await handler.handle(.getLevel(name: "AF")).formatDefault() == "0.500000\n")
        #expect(await handler.handle(.setLevel(name: "SQL", value: "0")).returnCode == .ok)
        #expect(await handler.handle(.setLevel(name: "MICGAIN", value: "0.5")).returnCode == .ok)
        #expect(await handler.handle(.setLevel(name: "ATT", value: "20")).returnCode == .ok)
        #expect(await handler.handle(.getLevel(name: "ATT")).formatDefault() == "20\n")
        #expect(await handler.handle(.setLevel(name: "KEYSPD", value: "20")).returnCode == .ok)
        #expect(await handler.handle(.getLevel(name: "KEYSPD")).formatDefault() == "20\n")
        let key = Data([0x45, 0x01, 0x67, 0x04, 0x35, 0x01, 0x67, 0x0D])
        #expect(await mock.recordedWrites == [Data([0x56, 0x7F, 0x0D]), Data([0x53, 0x00, 0x0D]), Data([0x4F, 0x31, 0x00, 0x07, 0x0D]), Data([0x42, 0x31, 0x0D]), key])
        let masks = await handler.hamlibLevelMasks()
        #expect(masks.set & (UInt64(1) << 3) != 0 && masks.get & (UInt64(1) << 3) != 0)
    }

    @Test func rx320AudioAndAGCUseNativeCommandsAndLocalReadback() async throws {
        let rig = try RigController(radio: .TenTec.rx320, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecLegacyProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.getLevel(name: "AGC")).formatDefault() == "5\n")
        #expect(await handler.handle(.setLevel(name: "AF", value: "1")).returnCode == .ok)
        #expect(await handler.handle(.setLevel(name: "AF", value: "0.5")).returnCode == .ok)
        #expect(await handler.handle(.getLevel(name: "AF")).formatDefault() == "0.500000\n")
        #expect(await handler.handle(.setLevel(name: "AGC", value: "3")).returnCode == .ok)
        #expect(await handler.handle(.getLevel(name: "AGC")).formatDefault() == "3\n")
        #expect(await mock.recordedWrites == [Data([0x43, 0x7F, 0, 0x0D]), Data([0x43, 0x7F, 31, 0x0D]), Data([0x47, 0x31, 0x0D])])
    }

    @Test func jupiterLevelsUseBinaryFieldsAndRadioReadback() async throws {
        let rig = try RigController(radio: .TenTec.jupiter, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecLegacyProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        try await rig.setLevel(.audioGain, value: 0.5)
        try await rig.setLevel(.rfGain, value: 1)
        try await rig.setLevel(.squelch, value: 0)
        try await rig.setLevel(.attenuator, value: 15)
        try await rig.setLevel(.agc, value: 5)
        try await rig.setLevel(.ifShift, value: -1000)
        #expect(await mock.recordedWrites == [Data([0x2A, 0x55, 63, 0x0D]), Data([0x2A, 0x49, 0, 0x0D]), Data([0x2A, 0x48, 0, 0x0D]), Self.cr("*J1"), Self.cr("*G2"), Data([0x2A, 0x50, 0xFC, 0x18, 0x0D])])
        await mock.setResponse(for: Self.cr("?U"), response: Data([0x55, 13, 0x0D]))
        await mock.setResponse(for: Self.cr("?I"), response: Data([0x49, 127, 0x0D]))
        await mock.setResponse(for: Self.cr("?J"), response: Self.cr("J1"))
        await mock.setResponse(for: Self.cr("?G"), response: Self.cr("G2"))
        await mock.setResponse(for: Self.cr("?P"), response: Data([0x50, 0xFC, 0x18, 0x0D]))
        #expect(abs(try await rig.level(.audioGain) - 13.0 / 127) < 0.0001)
        #expect(try await rig.level(.rfGain) == 0)
        #expect(try await rig.level(.attenuator) == 15)
        #expect(try await rig.level(.agc) == 5)
        #expect(try await rig.level(.ifShift) == -1000)
        await mock.setResponse(for: Self.cr("?G"), response: Self.cr("G9"))
        await #expect(throws: RigError.invalidResponse) { try await rig.level(.agc) }
    }

    @Test func jupiterNoiseFunctionsPreserveSharedFields() async throws {
        let rig = try RigController(radio: .TenTec.jupiter, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecLegacyProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        await mock.setResponse(for: Self.cr("?K"), response: Data([0x4B, 2, 1, 0, 0x0D]))
        #expect(await handler.handle(.getFunc(name: "NB")).formatDefault() == "1\n")
        #expect(await handler.handle(.getFunc(name: "NR")).formatDefault() == "1\n")
        #expect(await handler.handle(.getFunc(name: "ANF")).formatDefault() == "0\n")
        #expect(await handler.handle(.setFunc(name: "ANF", enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.setFunc(name: "NB", enabled: false)).returnCode == .ok)
        #expect(await mock.recordedWrites.suffix(4) == [Self.cr("?K"), Data([0x2A, 0x4B, 5, 1, 1, 0x0D]), Self.cr("?K"), Data([0x2A, 0x4B, 1, 1, 0, 0x0D])])
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.get & (UInt64(1) << 1) != 0 && masks.set & (UInt64(1) << 9) != 0)
        await mock.setResponse(for: Self.cr("?K"), response: Data([0x4B, 8, 1, 0, 0x0D]))
        #expect(await handler.handle(.setFunc(name: "ANF", enabled: true)).returnCode != .ok)
    }

    @Test func jupiterCoreCommandsUseNativeFormat() async throws {
        let rig = try RigController(radio: .TenTec.jupiter, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecLegacyProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        // tt538_set_freq reads the frequency back (jupiter.c:445-476).
        await mock.setResponse(for: Self.cr("?A"), response: Data([0x41, 0x00, 0xD5, 0x9F, 0x80, 0x0D]))
        try await radio.setFrequency(14_000_000, vfo: .a)
        #expect(try await radio.getFrequency(vfo: .a) == 14_000_000)
        await mock.setResponse(for: Self.cr("?M"), response: Self.cr("M12"))
        try await radio.setMode(.cw, vfo: .a)
        #expect(try await radio.getMode(vfo: .a) == .usb)
        await mock.setResponse(for: Self.cr("?S"), response: Self.cr("S0356"))
        #expect(try await radio.getSignalStrength().sUnits == 3)
        #expect(await mock.recordedWrites == [Data([0x2A, 0x41, 0x00, 0xD5, 0x9F, 0x80, 0x0D]), Self.cr("?A"), Self.cr("?A"), Self.cr("?M"), Self.cr("*M32"), Self.cr("?M"), Self.cr("?S")])
    }

    @Test func pegasusFunctionsPreserveSharedNoiseFlags() async throws {
        let rig = try RigController(radio: .TenTec.pegasus, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecLegacyProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setFunc(name: "NR", enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.setFunc(name: "ANF", enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.setFunc(name: "NR", enabled: false)).returnCode == .ok)
        #expect(await handler.handle(.setFunc(name: "VOX", enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.getFunc(name: "NR")).formatDefault() == "0\n")
        #expect(await handler.handle(.getFunc(name: "ANF")).formatDefault() == "1\n")
        #expect(await handler.handle(.getFunc(name: "VOX")).formatDefault() == "1\n")
        #expect(await mock.recordedWrites == [Self.cr("K10"), Self.cr("K11"), Self.cr("K01"), Self.cr("U1")])
    }

    @Test func pegasusAGCUsesThreeWireModesAndCachesRequestedValue() async throws {
        let rig = try RigController(radio: .TenTec.pegasus, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecLegacyProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.getLevel(name: "AGC")).formatDefault() == "2\n")
        for (mode, wire) in [(0, "G1"), (2, "G2"), (5, "G3")] {
            #expect(await handler.handle(.setLevel(name: "AGC", value: String(mode))).returnCode == .ok)
            #expect(await handler.handle(.getLevel(name: "AGC")).formatDefault() == "\(mode)\n")
            #expect(await mock.recordedWrites.last == Self.cr(wire))
        }
        #expect(await mock.recordedWrites == [Self.cr("G1"), Self.cr("G2"), Self.cr("G3")])
    }

    @Test func pegasusVOXDelayUsesDocumentedBinaryTiming() async throws {
        let rig = try RigController(radio: .TenTec.pegasus, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecLegacyProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setLevel(name: "VOXDELAY", value: "10")).returnCode == .ok)
        #expect(await handler.handle(.getLevel(name: "VOXDELAY")).formatDefault() == "10\n")
        #expect(await handler.handle(.setLevel(name: "VOXDELAY", value: "56")).returnCode != .ok)
        #expect(await mock.recordedWrites == [Data([0x55, 0x48, 47, 0x0D])])
    }

    @Test func pegasusFailedWritesDoNotChangeCachedSettings() async throws {
        let rig = try RigController(radio: .TenTec.pegasus, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecLegacyProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setLevel(name: "AF", value: "0.5")).returnCode == .ok)
        #expect(await handler.handle(.setFunc(name: "ANF", enabled: true)).returnCode == .ok)
        await mock.setShouldThrowOnWrite(true)
        #expect(await handler.handle(.setLevel(name: "AF", value: "0.8")).returnCode != .ok)
        #expect(await handler.handle(.getLevel(name: "AF")).formatDefault() == "0.500000\n")
        await mock.setShouldThrowOnWrite(true)
        #expect(await handler.handle(.setFunc(name: "ANF", enabled: false)).returnCode != .ok)
        #expect(await handler.handle(.getFunc(name: "ANF")).formatDefault() == "1\n")
    }

    @Test func thfBeatShiftUsesDocumentedNSFTQuery() async throws {
        let rig = try RigController(radio: .Kenwood.thF6A, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? THFamilyCAT)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Self.cr("NSFT 1"), response: Self.cr("NSFT 1"))
        await mock.setResponse(for: Self.cr("NSFT"), response: Self.cr("NSFT 1"))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setFunc(name: "BC", enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.getFunc(name: "BC")).formatDefault() == "1\n")
        await mock.setResponse(for: Self.cr("NSFT"), response: Self.cr("NSFT 2"))
        #expect(await handler.handle(.getFunc(name: "BC")).returnCode != .ok)
        #expect(await mock.recordedWrites == [Self.cr("NSFT 1"), Self.cr("NSFT"), Self.cr("NSFT")])
    }

    @Test(arguments: [RadioDefinition.Kenwood.thF6A, .Kenwood.thF7E])
    func thfVOXDelayUsesDocumentedDiscreteTimings(radio: RadioDefinition) async throws {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let protocolImpl = try #require(await rig.rawProtocol as? THFamilyCAT)
        let mock = try #require(await protocolImpl.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        for (tenths, code) in [(3, 0), (5, 1), (8, 2), (10, 3), (15, 4), (20, 5), (30, 6)] {
            await mock.setResponse(for: Self.cr("VXD \(code)"), response: Self.cr("VXD \(code)"))
            await mock.setResponse(for: Self.cr("VXD"), response: Self.cr("VXD \(code)"))
            #expect(await handler.handle(.setLevel(name: "VOXDELAY", value: String(tenths))).returnCode == .ok)
            #expect(await handler.handle(.getLevel(name: "VOXDELAY")).formatDefault() == "\(tenths)\n")
        }
        await mock.setResponse(for: Self.cr("VXD"), response: Self.cr("VXD 7"))
        #expect(await handler.handle(.getLevel(name: "VOXDELAY")).returnCode != .ok)
    }

    @Test(arguments: [RadioDefinition.Kenwood.thF6A, .Kenwood.thF7E])
    func thfPowerUsesSelectedBandAndDocumentedSteps(radio: RadioDefinition) async throws {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let protocolImpl = try #require(await rig.rawProtocol as? THFamilyCAT)
        let mock = try #require(await protocolImpl.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 1"))
        for (value, code) in [("1", 0), ("0.5", 1), ("0.05", 2)] {
            let command = "PC 1,\(code)"
            await mock.setResponse(for: Self.cr(command), response: Self.cr(command))
            await mock.setResponse(for: Self.cr("PC 1"), response: Self.cr(command))
            #expect(await handler.handle(.setLevel(name: "RFPOWER", value: value)).returnCode == .ok)
            let expected = code == 0 ? "1.000000\n" : code == 1 ? "0.500000\n" : "0.000000\n"
            #expect(await handler.handle(.getLevel(name: "RFPOWER")).formatDefault() == expected)
        }
        await mock.setResponse(for: Self.cr("PC 1"), response: Self.cr("PC 0,1"))
        #expect(await handler.handle(.getLevel(name: "RFPOWER")).returnCode != .ok)
    }

    @Test func tmSquelchUsesControlBandAndHexadecimalLevel() async throws {
        for definition in [RadioDefinition.Kenwood.tmD710, .Kenwood.tmV71] {
            let rig = try RigController(radio: definition, connection: .mock)
            try await rig.connect()
            let radio = try #require(await rig.rawProtocol as? TMFamilyCAT)
            let mock = try #require(await radio.transport as? MockSerialTransport)
            await mock.reset()
            await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 1,1"))
            await mock.setResponse(for: Self.cr("SQ 1,0F"), response: Self.cr("SQ 1,0F"))
            await mock.setResponse(for: Self.cr("SQ 1"), response: Self.cr("SQ 1,1F"))
            let handler = RigctldCommandHandler(rigController: rig)
            #expect(await handler.handle(.setLevel(name: "SQL", value: "0.5")).returnCode == .ok)
            #expect(await handler.handle(.getLevel(name: "SQL")).formatDefault() == "1.000000\n")
            await mock.setResponse(for: Self.cr("SQ 1"), response: Self.cr("SQ 0,1F"))
            #expect(await handler.handle(.getLevel(name: "SQL")).returnCode != .ok)
            #expect(await mock.recordedWrites == [Self.cr("BC"), Self.cr("SQ 1,0F"), Self.cr("BC"), Self.cr("SQ 1"), Self.cr("BC"), Self.cr("SQ 1")])
        }
    }

    @Test func tmPowerUsesInvertedDiscreteStages() async throws {
        let rig = try RigController(radio: .Kenwood.tmD710, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TMFamilyCAT)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 1,1"))
        await mock.setResponse(for: Self.cr("PC 1,1"), response: Self.cr("PC 1,1"))
        await mock.setResponse(for: Self.cr("PC 1"), response: Self.cr("PC 1,1"))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setLevel(name: "RFPOWER", value: "0.5")).returnCode == .ok)
        #expect(await handler.handle(.getLevel(name: "RFPOWER")).formatDefault() == "0.500000\n")
        await mock.setResponse(for: Self.cr("PC 1"), response: Self.cr("PC 0,1"))
        #expect(await handler.handle(.getLevel(name: "RFPOWER")).returnCode != .ok)
        #expect(await mock.recordedWrites == [Self.cr("BC"), Self.cr("PC 1,1"), Self.cr("BC"), Self.cr("PC 1"), Self.cr("BC"), Self.cr("PC 1")])
    }

    @Test func tmReversePreservesOtherFOFields() async throws {
        let rig = try RigController(radio: .Kenwood.tmD710, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TMFamilyCAT)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let original = "FO 1,0435000000,1,2,0,1,0,1,08,09,002,00600000,0"
        let updated = "FO 1,0435000000,1,2,1,1,0,1,08,09,002,00600000,0"
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 1,1"))
        await mock.setResponse(for: Self.cr("FO 1"), response: Self.cr(original))
        await mock.setResponse(for: Self.cr(updated), response: Self.cr(updated))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setFunc(name: "REV", enabled: true)).returnCode == .ok)
        await mock.setResponse(for: Self.cr("FO 1"), response: Self.cr(updated))
        #expect(await handler.handle(.getFunc(name: "REV")).formatDefault() == "1\n")
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.set & (UInt64(1) << 19) != 0 && masks.get & (UInt64(1) << 19) != 0)
        #expect(await mock.recordedWrites == [Self.cr("BC"), Self.cr("FO 1"), Self.cr(updated), Self.cr("BC"), Self.cr("FO 1")])
    }

    @Test func tmScanResumePreservesMenuAndValidatesMode() async throws {
        let mock = MockTransport()
        let radio = TMFamilyCAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        var fields = Array(repeating: "0", count: 42)
        fields[3] = "7"
        fields[35] = "2"
        let original = "MU " + fields.joined(separator: ",")
        fields[35] = "0"
        let updated = "MU " + fields.joined(separator: ",")
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(original))
        #expect(try await !radio.getFunction(.scanResume))
        await mock.setResponse(for: Self.cr(updated), response: Self.cr(updated))
        try await radio.setFunction(.scanResume, enabled: true)
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(updated))
        #expect(try await radio.getFunction(.scanResume))
        fields[35] = "3"
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr("MU " + fields.joined(separator: ",")))
        await #expect(throws: RigError.invalidResponse) { try await radio.setFunction(.scanResume, enabled: false) }
        #expect(await mock.recordedWrites == [Self.cr("MU"), Self.cr("MU"), Self.cr(updated), Self.cr("MU"), Self.cr("MU")])
    }

    @Test func thfSquelchUsesTheFrontPanelBandAndSixSteps() async throws {
        for definition in [RadioDefinition.Kenwood.thF6A, .Kenwood.thF7E] {
            let rig = try RigController(radio: definition, connection: .mock)
            try await rig.connect()
            let radio = try #require(await rig.rawProtocol as? THFamilyCAT)
            let mock = try #require(await radio.transport as? MockSerialTransport)
            await mock.reset()
            await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 1"))
            await mock.setResponse(for: Self.cr("SQ 1,02"), response: Self.cr("SQ 1,02"))
            await mock.setResponse(for: Self.cr("SQ 1"), response: Self.cr("SQ 1,05"))
            let handler = RigctldCommandHandler(rigController: rig)
            #expect(await handler.handle(.setLevel(name: "SQL", value: "0.5")).returnCode == .ok)
            #expect(await handler.handle(.getLevel(name: "SQL")).formatDefault() == "1.000000\n")
            await mock.setResponse(for: Self.cr("SQ 1"), response: Self.cr("SQ 0,05"))
            #expect(await handler.handle(.getLevel(name: "SQL")).returnCode != .ok)
            await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 2"))
            #expect(await handler.handle(.setLevel(name: "SQL", value: "0.5")).returnCode != .ok)
            #expect(await mock.recordedWrites == [Self.cr("BC"), Self.cr("SQ 1,02"), Self.cr("BC"), Self.cr("SQ 1"), Self.cr("BC"), Self.cr("SQ 1"), Self.cr("BC")])
        }
    }

    @Test func thfAttenuatorAndVOXGainUseDistinctWireScales() async throws {
        for definition in [RadioDefinition.Kenwood.thF6A, .Kenwood.thF7E] {
            let rig = try RigController(radio: definition, connection: .mock)
            try await rig.connect()
            let radio = try #require(await rig.rawProtocol as? THFamilyCAT)
            let mock = try #require(await radio.transport as? MockSerialTransport)
            await mock.reset()
            await mock.setResponse(for: Self.cr("ATT 1"), response: Self.cr("ATT 1"))
            await mock.setResponse(for: Self.cr("ATT"), response: Self.cr("ATT 1"))
            await mock.setResponse(for: Self.cr("VXG 4"), response: Self.cr("VXG 4"))
            await mock.setResponse(for: Self.cr("VXG"), response: Self.cr("VXG 4"))
            let handler = RigctldCommandHandler(rigController: rig)
            #expect(await handler.handle(.setLevel(name: "ATT", value: "20")).returnCode == .ok)
            #expect(await handler.handle(.getLevel(name: "ATT")).formatDefault() == "20\n")
            #expect(await handler.handle(.setLevel(name: "VOXGAIN", value: "0.5")).returnCode == .ok)
            #expect(await handler.handle(.getLevel(name: "VOXGAIN")).formatDefault() == "0.444444\n")
            await mock.setResponse(for: Self.cr("ATT"), response: Self.cr("ATT 2"))
            #expect(await handler.handle(.getLevel(name: "ATT")).returnCode != .ok)
            #expect(await mock.recordedWrites == [Self.cr("ATT 1"), Self.cr("ATT"), Self.cr("VXG 4"), Self.cr("VXG"), Self.cr("ATT")])
        }
    }

    @Test func thd74AttenuatorUsesSelectedBandAndBinaryValues() async throws {
        let rig = try RigController(radio: .Kenwood.thd74, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? THD72Protocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Self.cr("BC 1"), response: Self.cr("BC 1"))
        try await radio.selectVFO(.b)
        await mock.setResponse(for: Self.cr("RA 1,1"), response: Self.cr("RA 1,1"))
        await mock.setResponse(for: Self.cr("RA 1"), response: Self.cr("RA 1,1"))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setLevel(name: "ATT", value: "1")).returnCode == .ok)
        #expect(await handler.handle(.getLevel(name: "ATT")).formatDefault() == "1\n")
        let masks = await handler.hamlibLevelMasks()
        #expect(masks.set & (UInt64(1) << 1) != 0 && masks.get & (UInt64(1) << 1) != 0)
        await mock.setResponse(for: Self.cr("RA 1"), response: Self.cr("RA 0,1"))
        #expect(await handler.handle(.getLevel(name: "ATT")).returnCode != .ok)
        #expect(await mock.recordedWrites == [Self.cr("BC 1"), Self.cr("RA 1,1"), Self.cr("RA 1"), Self.cr("RA 1")])
    }

    @Test func thd7xVOXGainPreservesMenuAndUsesModelRounding() async throws {
        let mock = MockTransport()
        let d72 = THD72Protocol(transport: mock, capabilities: .full)
        try await d72.connect()
        var fields = Array(repeating: "0", count: 19)
        fields[3] = "3"
        let original = "MU " + fields.joined(separator: ",")
        fields[8] = "4"
        let update = "MU " + fields.joined(separator: ",")
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(original))
        await mock.setResponse(for: Self.cr(update), response: Self.cr(update))
        try await d72.setHamlibLevel(.voxGain, value: 0.5, model: "Kenwood TH-D72")
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(update))
        #expect(try await d72.hamlibLevel(.voxGain, model: "Kenwood TH-D72") == 4.0 / 9)
        #expect(await mock.recordedWrites == [Self.cr("MU"), Self.cr(update), Self.cr("MU")])

        for (definition, command) in [(RadioDefinition.Kenwood.thd74, "VG 4"), (.Kenwood.thd75, "VG 5")] {
            let rig = try RigController(radio: definition, connection: .mock)
            try await rig.connect()
            let radio = try #require(await rig.rawProtocol as? THD72Protocol)
            let serial = try #require(await radio.transport as? MockSerialTransport)
            await serial.reset()
            await serial.setResponse(for: Self.cr(command), response: Self.cr(command))
            await serial.setResponse(for: Self.cr("VG"), response: Self.cr("VG 9"))
            let handler = RigctldCommandHandler(rigController: rig)
            #expect(await handler.handle(.setLevel(name: "VOXGAIN", value: "0.5")).returnCode == .ok)
            #expect(await handler.handle(.getLevel(name: "VOXGAIN")).formatDefault() == "1.000000\n")
            let masks = await handler.hamlibLevelMasks()
            #expect(masks.set & (UInt64(1) << 21) != 0 && masks.get & (UInt64(1) << 21) != 0)
            await serial.setResponse(for: Self.cr("VG"), response: Self.cr("VG X"))
            #expect(await handler.handle(.getLevel(name: "VOXGAIN")).returnCode != .ok)
            #expect(await serial.recordedWrites == [Self.cr(command), Self.cr("VG"), Self.cr("VG")])
        }
    }

    @Test func thd75AudioGainUsesTwoHundredStepsThroughBridge() async throws {
        let rig = try RigController(radio: .Kenwood.thd75, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? THD72Protocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        await mock.setResponse(for: Self.cr("AG 101"), response: Self.cr("AG 101"))
        #expect(await handler.handle(.setLevel(name: "AF", value: "0.505")).returnCode == .ok)
        await mock.setResponse(for: Self.cr("AG"), response: Self.cr("AG 101"))
        #expect(await handler.handle(.getLevel(name: "AF")).formatDefault() == "0.505000\n")
        let masks = await handler.hamlibLevelMasks()
        #expect(masks.set & (UInt64(1) << 3) != 0 && masks.get & (UInt64(1) << 3) != 0)
        for invalid in ["AG 201", "AG 1", "AG 10X"] {
            await mock.setResponse(for: Self.cr("AG"), response: Self.cr(invalid))
            #expect(await handler.handle(.getLevel(name: "AF")).returnCode != .ok)
        }
        let before = await mock.recordedWrites.count
        #expect(await handler.handle(.setLevel(name: "AF", value: "1.1")).returnCode != .ok)
        #expect(await mock.recordedWrites.count == before)
    }

    @Test func thd74SquelchUsesSelectedBandAndRoundedSixSteps() async throws {
        for definition in [RadioDefinition.Kenwood.thd74, .Kenwood.thd75] {
            let rig = try RigController(radio: definition, connection: .mock)
            try await rig.connect()
            let radio = try #require(await rig.rawProtocol as? THD72Protocol)
            let mock = try #require(await radio.transport as? MockSerialTransport)
            await mock.reset()
            await mock.setResponse(for: Self.cr("BC 1"), response: Self.cr("BC 1"))
            try await radio.selectVFO(.b)
            await mock.setResponse(for: Self.cr("SQ 1,3"), response: Self.cr("SQ 1,3"))
            let handler = RigctldCommandHandler(rigController: rig)
            #expect(await handler.handle(.setLevel(name: "SQL", value: "0.5")).returnCode == .ok)
            await mock.setResponse(for: Self.cr("SQ 1"), response: Self.cr("SQ 1,3"))
            #expect(await handler.handle(.getLevel(name: "SQL")).formatDefault() == "0.600000\n")
            let masks = await handler.hamlibLevelMasks()
            #expect(masks.set & (UInt64(1) << 5) != 0 && masks.get & (UInt64(1) << 5) != 0)
            await mock.setResponse(for: Self.cr("SQ 1"), response: Self.cr("SQ 0,3"))
            #expect(await handler.handle(.getLevel(name: "SQL")).returnCode != .ok)
            #expect(await mock.recordedWrites == [Self.cr("BC 1"), Self.cr("SQ 1,3"), Self.cr("SQ 1"), Self.cr("SQ 1")])
        }
    }

    @Test func thd72SquelchIsReadOnlyAndNeverSendsPowerCommand() async throws {
        let rig = try RigController(radio: .Kenwood.thd72, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? THD72Protocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Self.cr("SQ 0"), response: Self.cr("SQ 0,4"))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.getLevel(name: "SQL")).formatDefault() == "0.800000\n")
        // dump_state reports Hamlib's TH-D72 masks, which declare SQL settable
        // (`thd72.c:1682` at ba5c3640c); the bridge still does not set it.
        let masks = await handler.hamlibLevelMasks()
        #expect(masks.get & (UInt64(1) << 5) != 0 && masks.set & (UInt64(1) << 5) != 0)
        #expect(await handler.handle(.setLevel(name: "SQL", value: "0.5")).returnCode != .ok)
        #expect(await mock.recordedWrites == [Self.cr("SQ 0")])
    }

    @Test func kenwoodBeatCancelModesHaveDistinctReadbackAndBridgeMask() async throws {
        let rig = try RigController(radio: .Kenwood.ts590SG, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? KenwoodProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID023;".utf8))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setFunc(name: "BC2", enabled: true)).returnCode == .ok)
        #expect(await mock.recordedWrites == [Data("BC2;".utf8), Data("ID;".utf8)])
        await mock.setResponse(for: Data("BC;".utf8), response: Data("BC2;".utf8))
        #expect(try await radio.getFunction(.beatCancel2))
        #expect(try await !radio.getFunction(.beatCancel))
        await mock.setResponse(for: Data("BC;".utf8), response: Data("BC1;".utf8))
        #expect(try await !radio.getFunction(.beatCancel2))
        #expect(try await radio.getFunction(.beatCancel))
        await mock.setResponse(for: Data("BC;".utf8), response: Data("BC3;".utf8))
        await #expect(throws: RigError.invalidResponse) { try await radio.getFunction(.beatCancel2) }
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.set & (UInt64(1) << 36) != 0 && masks.get & (UInt64(1) << 36) != 0)
        #expect(await handler.handle(.setFunc(name: "BC2", enabled: false)).returnCode == .ok)
        #expect(await mock.recordedWrites.suffix(2) == [Data("BC0;".utf8), Data("ID;".utf8)])
        let unsupported = KenwoodProtocol(transport: MockTransport(), capabilities: RadioCapabilitiesDatabase.Kenwood.ts450S)
        try await unsupported.connect()
        await #expect(throws: RigError.self) { try await unsupported.setFunction(.beatCancel2, enabled: true) }
    }

    @Test func legacyKenwoodAIPUsesMXAndValidatesReply() async throws {
        for caps in [RadioCapabilitiesDatabase.Kenwood.ts450S, RadioCapabilitiesDatabase.Kenwood.ts690S, RadioCapabilitiesDatabase.Kenwood.ts850S] {
            #expect(caps.supportedFunctions.contains(.advancedInterceptionPoint))
        }
        let mock = MockTransport()
        let radio = KenwoodProtocol(transport: mock, capabilities: RadioCapabilitiesDatabase.Kenwood.ts450S)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID009;".utf8))
        try await radio.setFunction(.advancedInterceptionPoint, enabled: true)
        await mock.setResponse(for: Data("MX;".utf8), response: Data("MX1;".utf8))
        #expect(try await radio.getFunction(.advancedInterceptionPoint))
        await mock.setResponse(for: Data("MX;".utf8), response: Data("MX2;".utf8))
        await #expect(throws: RigError.invalidResponse) { try await radio.getFunction(.advancedInterceptionPoint) }
        #expect(await mock.recordedWrites == [Data("MX1;".utf8), Data("ID;".utf8), Data("MX;".utf8), Data("MX;".utf8)])
    }

    @Test func thd72AIPUsesSelectedBandAndPreservesOtherFields() async throws {
        let mock = MockTransport()
        let radio = THD72Protocol(transport: mock, capabilities: .full)
        try await radio.connect()
        var fields = Array(repeating: "0", count: 19)
        fields[3] = "3"
        let original = "MU " + fields.joined(separator: ",")
        fields[5] = "1"
        let bandA = "MU " + fields.joined(separator: ",")
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(original))
        await mock.setResponse(for: Self.cr(bandA), response: Self.cr(bandA))
        try await radio.setFunction(.advancedInterceptionPoint, enabled: true)
        await mock.setResponse(for: Self.cr("BC 1"), response: Self.cr("BC 1"))
        try await radio.selectVFO(.sub)
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(bandA))
        #expect(try await !radio.getFunction(.advancedInterceptionPoint))
        fields[6] = "1"
        let bandB = "MU " + fields.joined(separator: ",")
        await mock.setResponse(for: Self.cr(bandB), response: Self.cr(bandB))
        try await radio.setFunction(.advancedInterceptionPoint, enabled: true)
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(bandB))
        #expect(try await radio.getFunction(.advancedInterceptionPoint))
        fields[6] = "2"
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr("MU " + fields.joined(separator: ",")))
        await #expect(throws: RigError.invalidResponse) { try await radio.getFunction(.advancedInterceptionPoint) }
        #expect(await mock.recordedWrites.suffix(8) == [Self.cr("MU"), Self.cr(bandA), Self.cr("BC 1"), Self.cr("MU"), Self.cr("MU"), Self.cr(bandB), Self.cr("MU"), Self.cr("MU")])
    }

    @Test func tmAIPUpdatesBothBandsAndReadsEither() async throws {
        let mock = MockTransport()
        let radio = TMFamilyCAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        var fields = Array(repeating: "0", count: 42)
        fields[3] = "7"
        fields[10] = "1"
        let original = "MU " + fields.joined(separator: ",")
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(original))
        #expect(try await radio.getFunction(.advancedInterceptionPoint))
        fields[11] = "1"
        let updated = "MU " + fields.joined(separator: ",")
        await mock.setResponse(for: Self.cr(updated), response: Self.cr(updated))
        try await radio.setFunction(.advancedInterceptionPoint, enabled: true)
        fields[10] = "2"
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr("MU " + fields.joined(separator: ",")))
        await #expect(throws: RigError.invalidResponse) { try await radio.getFunction(.advancedInterceptionPoint) }
        #expect(await mock.recordedWrites == [Self.cr("MU"), Self.cr("MU"), Self.cr(updated), Self.cr("MU")])
        let rig = try RigController(radio: .Kenwood.tmD710, connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.set & (UInt64(1) << 10) != 0 && masks.get & (UInt64(1) << 10) != 0)
        #expect(await handler.mapHamlibFuncBit("AIP") == .advancedInterceptionPoint)
    }

    @Test func thd72RepeaterOffsetPreservesMenuAndRejectsBadValues() async throws {
        let mock = MockTransport()
        let radio = THD72Protocol(transport: mock, capabilities: .full)
        try await radio.connect()
        let original = "MU " + Array(repeating: "0", count: 19).joined(separator: ",")
        var fields = Array(repeating: "0", count: 19)
        fields[18] = "1"
        let updated = "MU " + fields.joined(separator: ",")
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(original))
        await mock.setResponse(for: Self.cr(updated), response: Self.cr(updated))
        try await radio.setFunction(.automaticRepeaterOffset, enabled: true)
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(updated))
        #expect(try await radio.getFunction(.automaticRepeaterOffset))
        fields[18] = "2"
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr("MU " + fields.joined(separator: ",")))
        await #expect(throws: RigError.invalidResponse) { try await radio.getFunction(.automaticRepeaterOffset) }
        #expect(await mock.recordedWrites.suffix(4) == [Self.cr("MU"), Self.cr(updated), Self.cr("MU"), Self.cr("MU")])
    }

    @Test func thfRepeaterOffsetUsesAROAndBridgeMask() async throws {
        let mock = MockTransport()
        let radio = THFamilyCAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.setResponse(for: Self.cr("ARO 1"), response: Self.cr("ARO 1"))
        await mock.setResponse(for: Self.cr("ARO"), response: Self.cr("ARO 1"))
        try await radio.setFunction(.automaticRepeaterOffset, enabled: true)
        #expect(try await radio.getFunction(.automaticRepeaterOffset))
        await mock.setResponse(for: Self.cr("ARO"), response: Self.cr("ARO 2"))
        await #expect(throws: RigError.invalidResponse) { try await radio.getFunction(.automaticRepeaterOffset) }
        let rig = try RigController(radio: .Kenwood.thF6A, connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.set & (UInt64(1) << 15) != 0 && masks.get & (UInt64(1) << 15) != 0)
        #expect(await handler.mapHamlibFuncBit("ARO") == .automaticRepeaterOffset)
        let proto = try #require(await rig.rawProtocol as? THFamilyCAT)
        let bridgeMock = try #require(await proto.transport as? MockSerialTransport)
        await bridgeMock.reset()
        await bridgeMock.setResponse(for: Self.cr("ARO 1"), response: Self.cr("ARO 1"))
        let result = await handler.handle(.setFunc(name: "ARO", enabled: true))
        #expect(result.returnCode == .ok)
        #expect(await bridgeMock.recordedWrites == [Self.cr("ARO 1")])
    }

    @Test func tmRepeaterOffsetPreservesAndValidatesMenuRecord() async throws {
        let mock = MockTransport()
        let radio = TMFamilyCAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        var fields = Array(repeating: "0", count: 42)
        fields[8] = "05"
        fields[28] = "0A"
        let original = "MU " + fields.joined(separator: ",")
        fields[22] = "1"
        let updated = "MU " + fields.joined(separator: ",")
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(original))
        await mock.setResponse(for: Self.cr(updated), response: Self.cr(updated))
        try await radio.setFunction(.automaticRepeaterOffset, enabled: true)
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(updated))
        #expect(try await radio.getFunction(.automaticRepeaterOffset))
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr("MU 0,1"))
        await #expect(throws: RigError.invalidResponse) { try await radio.setFunction(.automaticRepeaterOffset, enabled: false) }
        #expect(await mock.recordedWrites == [Self.cr("MU"), Self.cr(updated), Self.cr("MU"), Self.cr("MU")])
    }

    @Test func thd72MenuLevelsPreserveOtherFields() async throws {
        let mock = MockTransport()
        let radio = THD72Protocol(transport: mock, capabilities: .full)
        try await radio.connect()
        let original = "MU " + Array(repeating: "0", count: 19).joined(separator: ",")
        var fields = Array(repeating: "0", count: 19)
        fields[9] = "4"
        let updated = "MU " + fields.joined(separator: ",")
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(original))
        await mock.setResponse(for: Self.cr(updated), response: Self.cr(updated))
        try await radio.setHamlibLevel(.voxDelay, value: 15_000, model: "Kenwood TH-D72")
        #expect(await mock.recordedWrites.suffix(2) == [Self.cr("MU"), Self.cr(updated)])
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(updated))
        #expect(try await radio.hamlibLevel(.voxDelay, model: "Kenwood TH-D72") == 15_000)
        fields[13] = "3"
        let balance = "MU " + fields.joined(separator: ",")
        await mock.setResponse(for: Self.cr(balance), response: Self.cr(balance))
        try await radio.setHamlibLevel(.balance, value: 0.75, model: "Kenwood TH-D72")
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(balance))
        #expect(try await radio.hamlibLevel(.balance, model: "Kenwood TH-D72") == 0.75)
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr("MU 0"))
        await #expect(throws: RigError.invalidResponse) { try await radio.hamlibLevel(.balance, model: "Kenwood TH-D72") }
    }

    @Test func thd75AndThd74UseDistinctDelayTables() async throws {
        let mock = MockTransport()
        let radio = THD72Protocol(transport: mock, capabilities: .full, family: .thd74)
        try await radio.connect()
        await mock.setResponse(for: Self.cr("VD 2"), response: Self.cr("VD 2"))
        try await radio.setHamlibLevel(.voxDelay, value: 7, model: "Kenwood TH-D75")
        await mock.setResponse(for: Self.cr("VD"), response: Self.cr("VD 2"))
        #expect(try await radio.hamlibLevel(.voxDelay, model: "Kenwood TH-D75") == 8)
        #expect(try await radio.hamlibLevel(.voxDelay, model: "Kenwood TH-D74") == 7500)
        await mock.setResponse(for: Self.cr("VD"), response: Self.cr("VD 7"))
        await #expect(throws: RigError.invalidResponse) { try await radio.hamlibLevel(.voxDelay, model: "Kenwood TH-D75") }
        await #expect(throws: RigError.self) { try await radio.setHamlibLevel(.voxDelay, value: 31, model: "Kenwood TH-D75") }
    }

    @Test func thfBalanceUsesItsSignedReadback() async throws {
        let mock = MockTransport()
        let radio = THFamilyCAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.setResponse(for: Self.cr("BAL 1"), response: Self.cr("OK"))
        try await radio.setHamlibLevel(.balance, value: 0.75, model: "Kenwood TH-F6A")
        await mock.setResponse(for: Self.cr("BAL"), response: Self.cr("BAL 8"))
        #expect(try await radio.hamlibLevel(.balance, model: "Kenwood TH-F7E") == -1)
        await mock.setResponse(for: Self.cr("BAL"), response: Self.cr("BAL 9"))
        await #expect(throws: RigError.invalidResponse) { try await radio.hamlibLevel(.balance, model: "Kenwood TH-F7E") }
    }

    @Test func tmToneTargetsTheControlBandAndPreservesTheRecord() async throws {
        let mock = MockTransport()
        let radio = TMFamilyCAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        let updated = "FO 1,0435000000,1,2,1,1,0,1,08,09,002,00600000,0"
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 1,1"))
        await mock.setResponse(for: Self.cr("FO 1"), response: Self.cr(classic))
        await mock.setResponse(for: Self.cr(updated), response: Self.cr(updated))
        try await radio.setFunction(.ctcssTone, enabled: true)
        #expect(await mock.recordedWrites == [Self.cr("BC"), Self.cr("FO 1"), Self.cr(updated)])
        await mock.setResponse(for: Self.cr("FO 1"), response: Self.cr(updated))
        #expect(try await radio.getFunction(.ctcssTone))
        #expect(!(try await radio.getFunction(.ctcssSquelch)))
    }

    @Test func tmLockUsesLK() async throws {
        let mock = MockTransport()
        let radio = TMFamilyCAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Self.cr("LK 1"), response: Self.cr("LK 1"))
        try await radio.setFunction(.lock, enabled: true)
        await mock.setResponse(for: Self.cr("LK"), response: Self.cr("LK 0"))
        #expect(!(try await radio.getFunction(.lock)))
        await mock.setResponse(for: Self.cr("LK"), response: Self.cr("LK"))
        await #expect(throws: RigError.self) { _ = try await radio.getFunction(.lock) }
    }

    @Test func thd72TsqlSetsItem24OnTheSelectedBand() async throws {
        let mock = MockTransport()
        let radio = THD72Protocol(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Self.cr("BC 1"), response: Self.cr("BC 1"))
        try await radio.selectVFO(.b)
        let updated = "FO 1,0435000000,1,2,1,0,1,1,08,09,002,00600000,0"
        await mock.setResponse(for: Self.cr("FO 1"), response: Self.cr(classic))
        await mock.setResponse(for: Self.cr(updated), response: Self.cr(updated))
        try await radio.setFunction(.ctcssSquelch, enabled: true)
        #expect(await mock.recordedWrites.suffix(2) == [Self.cr("FO 1"), Self.cr(updated)])
        // Character 24 of the record is the ct flag Hamlib toggles.
        #expect(Array(updated)[24] == "1" && Array(classic)[24] == "0")
    }

    @Test func thd74ToneUsesToneEnabledField() async throws {
        let mock = MockTransport()
        let radio = THD72Protocol(transport: mock, capabilities: .full, family: .thd74)
        try await radio.connect()
        await mock.reset()
        var fields = try KenwoodFOLayout.thd74.parse(modern, vfo: .a)
        fields[8] = "1"
        let updated = "FO " + fields.joined(separator: ",")
        await mock.setResponse(for: Self.cr("FO 0"), response: Self.cr(modern))
        await mock.setResponse(for: Self.cr(updated), response: Self.cr(updated))
        try await radio.setFunction(.ctcssTone, enabled: true)
        #expect(await mock.recordedWrites == [Self.cr("FO 0"), Self.cr(updated)])
    }

    @Test func thd75VOXIsEchoed() async throws {
        let mock = MockTransport()
        let radio = THD72Protocol(transport: mock, capabilities: RadioCapabilitiesDatabase.Kenwood.thd75, family: .thd74)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Self.cr("VX 1"), response: Self.cr("VX 1"))
        try await radio.setFunction(.vox, enabled: true)
        await mock.setResponse(for: Self.cr("VX"), response: Self.cr("VX 1"))
        #expect(try await radio.getFunction(.vox))
    }

    @Test func thfLockUsesLK() async throws {
        let mock = MockTransport()
        let radio = THFamilyCAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Self.cr("LK 0"), response: Self.cr("LK 0"))
        try await radio.setFunction(.lock, enabled: false)
        await mock.setResponse(for: Self.cr("LK"), response: Self.cr("LK 1"))
        #expect(try await radio.getFunction(.lock))
        await #expect(throws: RigError.self) { try await radio.setFunction(.ctcssTone, enabled: true) }
    }

    @Test func newcatAndFTX1DCSModes() async throws {
        let mock = MockTransport()
        let ft991 = try #require(RadioDefinition.Yaesu.ft991.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await ft991.connect()
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0800;".utf8))
        try await ft991.setFunction(.dcsSquelch, enabled: true)
        await mock.setResponse(for: Data("CT0;".utf8), response: Data("CT03;".utf8))
        #expect(try await ft991.getFunction(.dcsSquelch))
        #expect(await mock.recordedWrites == [Data("CT03;".utf8), Data("ID;".utf8), Data("CT0;".utf8)])

        let mock2 = MockTransport()
        let ftx = try #require(RadioDefinition.Yaesu.ftx1.createProtocol(transport: mock2) as? YaesuCATProtocol)
        try await ftx.connect()
        await mock2.reset()
        await mock2.setResponse(for: Data("ID;".utf8), response: Data("ID0800;".utf8))
        await mock2.setResponse(for: Data("CT0;".utf8), response: Data("CT01;".utf8))
        try await ftx.setFunction(.dcsSquelch, enabled: true)
        await mock2.setResponse(for: Data("CT0;".utf8), response: Data("CT03;".utf8))
        #expect(try await ftx.getFunction(.dcsSquelch))
        try await ftx.setFunction(.dcsSquelch, enabled: false)
        #expect(await mock2.recordedWrites == [Data("CT0;".utf8), Data("CT03;".utf8), Data("ID;".utf8), Data("CT0;".utf8), Data("CT0;".utf8), Data("CT00;".utf8), Data("ID;".utf8)])
    }

    @Test func orionIFAndAntiVOXUseMainReceiverAndValidateReplies() async throws {
        let mock = MockTransport()
        let radio = TenTecOrionProtocol(transport: mock, radioModel: .orionII, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        try await radio.setHamlibLevel(.ifShift, value: -250, model: "Ten-Tec Orion II (TT-566)")
        try await radio.setHamlibLevel(.antiVOX, value: 0.5, model: "Ten-Tec Orion II (TT-566)")
        await mock.setResponse(for: Self.cr("?RMP"), response: Self.cr("@RMP-250"))
        await mock.setResponse(for: Self.cr("?TA"), response: Self.cr("@TA50"))
        #expect(try await radio.hamlibLevel(.ifShift, model: "Ten-Tec Orion II (TT-566)") == -250)
        #expect(try await radio.hamlibLevel(.antiVOX, model: "Ten-Tec Orion II (TT-566)") == 0.5)
        await mock.setResponse(for: Self.cr("?RMP"), response: Self.cr("@RSP100"))
        await #expect(throws: RigError.invalidResponse) { try await radio.hamlibLevel(.ifShift, model: "Ten-Tec Orion II (TT-566)") }
        #expect(await mock.recordedWrites == [Self.cr("*RMP-250"), Self.cr("*TA50"), Self.cr("?RMP"), Self.cr("?TA"), Self.cr("?RMP")])
    }

    @Test func orionVOXAndTunerUseManufacturerASCIIFrames() async throws {
        let mock = MockTransport()
        let radio = TenTecOrionProtocol(transport: mock, radioModel: .orion, capabilities: RadioCapabilitiesDatabase.tenTecOrion)
        try await radio.connect()
        await mock.reset()
        try await radio.setFunction(.vox, enabled: true)
        try await radio.setFunction(.tuner, enabled: false)
        try await radio.setHamlibLevel(.voxDelay, value: 15, model: "Ten-Tec Orion (TT-565)")
        await mock.setResponse(for: Self.cr("?TV"), response: Self.cr("@TV1"))
        await mock.setResponse(for: Self.cr("?TT"), response: Self.cr("@TT0"))
        await mock.setResponse(for: Self.cr("?TH"), response: Self.cr("@TH1.50"))
        #expect(try await radio.getFunction(.vox))
        #expect(try await !radio.getFunction(.tuner))
        #expect(try await radio.hamlibLevel(.voxDelay, model: "Ten-Tec Orion (TT-565)") == 15)
        await mock.setResponse(for: Self.cr("?TH"), response: Self.cr("@TH11"))
        await #expect(throws: RigError.invalidResponse) { try await radio.hamlibLevel(.voxDelay, model: "Ten-Tec Orion (TT-565)") }
        await #expect(throws: RigError.self) { try await radio.setHamlibLevel(.voxDelay, value: 101, model: "Ten-Tec Orion (TT-565)") }
        #expect(await mock.recordedWrites == [Self.cr("*TV1"), Self.cr("*TT0"), Self.cr("*TH1.50"), Self.cr("?TV"), Self.cr("?TT"), Self.cr("?TH"), Self.cr("?TH")])
    }

    @Test func orionVOXLevelsAndFunctionsReachTheBridge() async throws {
        let rig = try RigController(radio: .TenTec.orion, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecOrionProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await rig.writableHamlibLevels.contains(.voxDelay))
        #expect(await rig.readableHamlibLevels.contains(.voxDelay))
        let setLevel = await handler.handle(.setLevel(name: "VOXDELAY", value: "15"))
        let setFunction = await handler.handle(.setFunc(name: "VOX", enabled: true))
        #expect(setLevel.returnCode == .ok && setFunction.returnCode == .ok)
        #expect(await mock.recordedWrites == [Self.cr("*TH1.50"), Self.cr("*TV1")])
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.get & (UInt64(1) << 3) != 0 && masks.set & (UInt64(1) << 30) != 0)
    }

    @Test func eagleLevelsAndNoiseFunctionsUseEagleCommands() async throws {
        let rig = try RigController(radio: .TenTec.eagle, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecOrionProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        for (name, value, query, reply, expected) in [("PREAMP", "10", "RME", "RME1", "10\n"), ("ATT", "12", "RMT", "RMT1", "12\n"), ("AGC", "2", "RMA", "RMAF", "2\n"), ("RFPOWER", "0.5", "TP", "TP50", "0.500000\n"), ("NR", "0.5", "RMNN", "RMNN5", "0.500000\n")] {
            await mock.setResponse(for: Self.cr("?" + query), response: Self.cr("@" + reply))
            #expect(await handler.handle(.setLevel(name: name, value: value)).returnCode == .ok)
            #expect(await handler.handle(.getLevel(name: name)).formatDefault() == expected)
        }
        await mock.setResponse(for: Self.cr("?RMNA"), response: Self.cr("@RMNA1"))
        #expect(await handler.handle(.setFunc(name: "ANF", enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.getFunc(name: "ANF")).formatDefault() == "1\n")
        #expect(await handler.handle(.getFunc(name: "NR")).formatDefault() == "1\n")
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.get & (UInt64(1) << 9) != 0 && masks.get & (UInt64(1) << 1) == 0)
    }

    @Test func orionAudioSquelchAndVOXGainUseTheirWireScales() async throws {
        for definition in [RadioDefinition.TenTec.orion, .TenTec.orionII] {
            let rig = try RigController(radio: definition, connection: .mock)
            try await rig.connect()
            let radio = try #require(await rig.rawProtocol as? TenTecOrionProtocol)
            let mock = try #require(await radio.transport as? MockSerialTransport)
            await mock.reset()
            let handler = RigctldCommandHandler(rigController: rig)
            await mock.setResponse(for: Self.cr("?UM"), response: Self.cr("@UM127"))
            await mock.setResponse(for: Self.cr("?RMS"), response: Self.cr("@RMS-63"))
            await mock.setResponse(for: Self.cr("?TG"), response: Self.cr("@TG50"))
            for name in ["AF", "SQL", "VOXGAIN"] {
                #expect(await handler.handle(.setLevel(name: name, value: "0.5")).returnCode == .ok)
                #expect(await handler.handle(.getLevel(name: name)).returnCode == .ok)
            }
            #expect(await mock.recordedWrites == [Self.cr("*UM127"), Self.cr("?UM"), Self.cr("*RMS-63"), Self.cr("?RMS"), Self.cr("*TG50"), Self.cr("?TG")])
            await mock.setResponse(for: Self.cr("?RMS"), response: Self.cr("@RMS1"))
            #expect(await handler.handle(.getLevel(name: "SQL")).returnCode != .ok)
        }
    }

    @Test func orionAttenuatorUsesSixDBStages() async throws {
        let rig = try RigController(radio: .TenTec.orion, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecOrionProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        await mock.setResponse(for: Self.cr("?RMT"), response: Self.cr("@RMT2"))
        #expect(await handler.handle(.setLevel(name: "ATT", value: "17")).returnCode == .ok)
        #expect(await handler.handle(.getLevel(name: "ATT")).formatDefault() == "12\n")
        await mock.setResponse(for: Self.cr("?RMT"), response: Self.cr("@RMT4"))
        #expect(await handler.handle(.getLevel(name: "ATT")).returnCode != .ok)
        #expect(await mock.recordedWrites == [Self.cr("*RMT2"), Self.cr("?RMT"), Self.cr("?RMT")])
    }

    @Test func orionPowerAndCWPitchUseNativeUnits() async throws {
        let rig = try RigController(radio: .TenTec.orion, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecOrionProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        await mock.setResponse(for: Self.cr("?TP"), response: Self.cr("@TP50"))
        await mock.setResponse(for: Self.cr("?CT"), response: Self.cr("@CT700"))
        #expect(await handler.handle(.setLevel(name: "RFPOWER", value: "0.5")).returnCode == .ok)
        #expect(await handler.handle(.getLevel(name: "RFPOWER")).formatDefault() == "0.500000\n")
        #expect(await handler.handle(.setLevel(name: "CWPITCH", value: "700")).returnCode == .ok)
        #expect(await handler.handle(.getLevel(name: "CWPITCH")).formatDefault() == "700\n")
        await mock.setResponse(for: Self.cr("?CT"), response: Self.cr("@CT1201"))
        #expect(await handler.handle(.getLevel(name: "CWPITCH")).returnCode != .ok)
        #expect(await mock.recordedWrites == [Self.cr("*TP50"), Self.cr("?TP"), Self.cr("*CT700"), Self.cr("?CT"), Self.cr("?CT")])
    }

    @Test func orionAGCIncludesUserMode() async throws {
        let rig = try RigController(radio: .TenTec.orion, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecOrionProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        for (value, code) in [(0, "O"), (2, "F"), (3, "S"), (4, "P"), (5, "M")] {
            await mock.setResponse(for: Self.cr("?RMA"), response: Self.cr("@RMA" + code))
            #expect(await handler.handle(.setLevel(name: "AGC", value: String(value))).returnCode == .ok)
            #expect(await handler.handle(.getLevel(name: "AGC")).formatDefault() == "\(value)\n")
        }
        await mock.setResponse(for: Self.cr("?RMA"), response: Self.cr("@RMAX"))
        #expect(await handler.handle(.getLevel(name: "AGC")).returnCode != .ok)
        let before = await mock.recordedWrites.count
        #expect(await handler.handle(.setLevel(name: "AGC", value: "1")).returnCode != .ok)
        #expect(await mock.recordedWrites.count == before)
    }

    @Test func orionReceiverMicCompressorAndKeySpeedLevels() async throws {
        let rig = try RigController(radio: .TenTec.orion, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecOrionProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        let cases = [("RF", "0.5", "RMG50", "0.500000"), ("MICGAIN", "0.5", "TM50", "0.500000"),
                     ("COMP", "0.5", "TS4", "0.444444"), ("KEYSPD", "25", "CS25", "25")]
        for (name, value, command, expected) in cases {
            let prefix = String(command.prefix { $0.isLetter })
            await mock.setResponse(for: Self.cr("?" + prefix), response: Self.cr("@" + command))
            #expect(await handler.handle(.setLevel(name: name, value: value)).returnCode == .ok)
            #expect(await handler.handle(.getLevel(name: name)).formatDefault() == expected + "\n")
        }
        await mock.setResponse(for: Self.cr("?TS"), response: Self.cr("@TS10"))
        #expect(await handler.handle(.getLevel(name: "COMP")).returnCode != .ok)
    }

    @Test func orionHamlibNoiseReductionMapsToBlankerLevel() async throws {
        let rig = try RigController(radio: .TenTec.orion, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecOrionProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        await mock.setResponse(for: Self.cr("?RMNB"), response: Self.cr("@RMNB4"))
        #expect(await handler.handle(.setFunc(name: "NB", enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.getFunc(name: "NB")).formatDefault() == "1\n")
        #expect(await handler.handle(.setLevel(name: "NR", value: "0.5")).returnCode == .ok)
        #expect(await handler.handle(.getLevel(name: "NR")).formatDefault() == "0.400000\n")
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.set & (UInt64(1) << 1) != 0 && masks.get & (UInt64(1) << 1) != 0)
        await mock.setResponse(for: Self.cr("?RMNB"), response: Self.cr("@RMNBX"))
        #expect(await handler.handle(.getFunc(name: "NB")).returnCode != .ok)
        #expect(await mock.recordedWrites == [Self.cr("*RMNB4"), Self.cr("?RMNB"), Self.cr("*RMNB4"), Self.cr("?RMNB"), Self.cr("?RMNB")])
    }

    @Test func orionPreampUsesTwentyDBStage() async throws {
        let rig = try RigController(radio: .TenTec.orion, connection: .mock)
        try await rig.connect()
        let radio = try #require(await rig.rawProtocol as? TenTecOrionProtocol)
        let mock = try #require(await radio.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        await mock.setResponse(for: Self.cr("?RME"), response: Self.cr("@RME1"))
        #expect(await handler.handle(.setLevel(name: "PREAMP", value: "20")).returnCode == .ok)
        #expect(await handler.handle(.getLevel(name: "PREAMP")).formatDefault() == "20\n")
        #expect(await rig.capabilities.preampLevels == [20])
        #expect(await handler.handle(.setLevel(name: "PREAMP", value: "10")).returnCode != .ok)
        await mock.setResponse(for: Self.cr("?RME"), response: Self.cr("@RME2"))
        #expect(await handler.handle(.getLevel(name: "PREAMP")).returnCode != .ok)
        #expect(await mock.recordedWrites == [Self.cr("*RME1"), Self.cr("?RME"), Self.cr("?RME")])
    }

    @Test func orionLockAddressesVFOA() async throws {
        let mock = MockTransport()
        let radio = TenTecOrionProtocol(transport: mock, radioModel: .orionII, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        try await radio.setFunction(.lock, enabled: true)
        try await radio.setFunction(.lock, enabled: false)
        #expect(await mock.recordedWrites == [Self.cr("*AL"), Self.cr("*AU")])
        await mock.setResponse(for: Self.cr("?AU"), response: Self.cr("@AL"))
        #expect(try await radio.getFunction(.lock))
    }

    // MARK: Yaesu CT0

    private func yaesu(_ radio: RadioDefinition, ct: String) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("CT0;".utf8), response: Data("CT0\(ct);".utf8))
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0840;".utf8))
        return (rig, mock)
    }

    /// newcat_get_func: TONE is CT0 2, TSQL CT0 1 (newcat.c:6859).
    @Test func newcatToneAndTsqlReadDistinctCodes() async throws {
        let (rig, _) = try await yaesu(.Yaesu.ft991, ct: "1")
        #expect(!(try await rig.getFunction(.ctcssTone)))
        #expect(try await rig.getFunction(.ctcssSquelch))
    }

    @Test(arguments: [
        // (current CT, function, enabled, expected write)
        ("0", RigFunction.ctcssTone, true, "CT01;"), ("2", .ctcssTone, true, nil),
        ("2", .ctcssTone, false, "CT00;"), ("1", .ctcssSquelch, true, "CT02;"),
        ("2", .ctcssSquelch, false, "CT01;"), ("0", .ctcssSquelch, false, nil),
    ] as [(String, RigFunction, Bool, String?)])
    func ftx1ToneReadModifyWrite(current: String, function: RigFunction, enabled: Bool, write: String?) async throws {
        let (rig, mock) = try await yaesu(.Yaesu.ftx1, ct: current)
        try await rig.setFunction(function, enabled: enabled)
        let sets = await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
            .filter { $0 != "CT0;" && $0 != "ID;" }
        #expect(sets == (write.map { [$0] } ?? []))
    }
}
