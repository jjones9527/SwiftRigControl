import Foundation
import Testing
@testable import RigControl

/// TH-F6A / TH-F7E parameters (Hamlib `th_set_parm` / `th_get_parm`, th.c:1008-1115).
@Suite struct THFParameterTests {

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }

    private func connect(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (rig, mock)
    }

    @Test(arguments: [RadioDefinition.Kenwood.thF6A, .Kenwood.thF7E])
    func declaresHamlibsThreeParameters(radio: RadioDefinition) async throws {
        let (rig, _) = try await connect(radio)
        #expect(await rig.writableParameters == [.autoPowerOff, .beep, .backlight])
        #expect(await rig.readableParameters == [.autoPowerOff, .beep, .backlight])
    }

    @Test func writesUseHamlibsThresholds() async throws {
        let (rig, mock) = try await connect(.Kenwood.thF6A)
        for (parameter, value, wire) in [
            (HamlibParameter.beep, 1.0, "BEP 1"), (.beep, 0, "BEP 0"),
            (.backlight, 0.25, "LMP 1"), (.backlight, 0, "LMP 0"),
            (.autoPowerOff, 31, "APO 2"), (.autoPowerOff, 30, "APO 1"), (.autoPowerOff, 1, "APO 1"), (.autoPowerOff, 0, "APO 0"),
        ] {
            await mock.reset()
            await mock.setResponse(for: Self.cr(wire), response: Self.cr(wire))
            try await rig.setParameter(parameter, value: value)
            #expect(await mock.recordedWrites == [Self.cr(wire)], "\(parameter) \(value)")
        }
    }

    @Test func readsDecodeTheStatusDigit() async throws {
        let (rig, mock) = try await connect(.Kenwood.thF6A)
        await mock.setResponse(for: Self.cr("APO"), response: Self.cr("APO 2"))
        #expect(try await rig.parameter(.autoPowerOff) == 60)
        await mock.setResponse(for: Self.cr("BEP"), response: Self.cr("BEP 1"))
        #expect(try await rig.parameter(.beep) == 1)
        await mock.setResponse(for: Self.cr("LMP"), response: Self.cr("LMP 0"))
        #expect(try await rig.parameter(.backlight) == 0)
        await mock.setResponse(for: Self.cr("APO"), response: Self.cr("APO 7"))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.parameter(.autoPowerOff) }
        await mock.setResponse(for: Self.cr("BEP"), response: Self.cr("LMP 1"))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.parameter(.beep) }
    }

    @Test func rigctldFramesAndMasks() async throws {
        let (rig, mock) = try await connect(.Kenwood.thF7E)
        let handler = RigctldCommandHandler(rigController: rig)
        await mock.setResponse(for: Self.cr("LMP"), response: Self.cr("LMP 1"))
        #expect(await handler.handle(.getParm(name: "BACKLIGHT")).data == ["1.000000"])
        await mock.setResponse(for: Self.cr("APO"), response: Self.cr("APO 1"))
        #expect(await handler.handle(.getParm(name: "APO")).data == ["30"])
        // APO 1<<1, BACKLIGHT 1<<2, BEEP 1<<4.
        #expect(await handler.hamlibParameterMasks().get == 0x16)
    }

    @Test func otherKenwoodHandheldsServeNone() async throws {
        let (rig, _) = try await connect(.Kenwood.thd74)
        #expect(await rig.writableParameters.isEmpty)
    }
}

/// TH-D72 auto power-off and TH-D74 time (Hamlib thd72.c:1162-1230, thd74.c:1690-1725).
@Suite struct THD7ParameterTests {

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }
    // 19 single-hex-digit menu items; item 3 is APO.
    private static func menu(apo: Int) -> String {
        var f = "0,1,2,0,4,5,6,7,8,9,0,1,2,3,4,5,6,7,8".split(separator: ",").map(String.init)
        f[3] = String(apo)
        return "MU " + f.joined(separator: ",")
    }

    private func connect(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (rig, mock)
    }

    @Test func d72ApoReadsThroughTheTable() async throws {
        let (rig, mock) = try await connect(.Kenwood.thd72)
        let cases: [(Int, Double)] = [(0, 0), (1, 15), (2, 30), (3, 60)]
        for (digit, minutes) in cases {
            await mock.setResponse(for: Self.cr("MU"), response: Self.cr(Self.menu(apo: digit)))
            #expect(try await rig.parameter(.autoPowerOff) == minutes)
        }
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(Self.menu(apo: 4)))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.parameter(.autoPowerOff) }
    }

    @Test func d72ApoWritesChangeOnlyItemThree() async throws {
        let (rig, mock) = try await connect(.Kenwood.thd72)
        let cases: [(Double, Int)] = [(0, 0), (10, 1), (15, 1), (16, 2), (30, 2), (31, 3), (120, 3)]
        for (minutes, digit) in cases {
            await mock.reset()
            await mock.setResponse(for: Self.cr("MU"), response: Self.cr(Self.menu(apo: 0)))
            await mock.setResponse(for: Self.cr(Self.menu(apo: digit)), response: Self.cr(Self.menu(apo: digit)))
            try await rig.setParameter(.autoPowerOff, value: minutes)
            #expect(await mock.recordedWrites == [Self.cr("MU"), Self.cr(Self.menu(apo: digit))], "\(minutes)")
        }
    }

    @Test func d74TimeIsReadOnlyAndValidated() async throws {
        let (rig, mock) = try await connect(.Kenwood.thd74)
        #expect(await rig.writableParameters.isEmpty)
        #expect(await rig.readableParameters == [.time])
        await mock.setResponse(for: Self.cr("RT"), response: Self.cr("RT 261206134501"))
        // 13:45:01 as seconds since midnight. Typed outside #expect: the Swift 6.2
        // type checker gives up on the arithmetic inside the macro.
        let expected: Double = 13 * 3600 + 45 * 60 + 1
        let time = try await rig.parameter(.time)
        #expect(time == expected)
        await mock.setResponse(for: Self.cr("RT"), response: Self.cr("RT 261206254501"))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.parameter(.time) }
        await mock.setResponse(for: Self.cr("RT"), response: Self.cr("RT 20261206134501"))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.parameter(.time) }
    }

    @Test func otherModelsServeNone() async throws {
        let (d75, _) = try await connect(.Kenwood.thd75)
        #expect(await d75.readableParameters.isEmpty)
        let (d72, _) = try await connect(.Kenwood.thd72)
        #expect(await d72.readableParameters == [.autoPowerOff, .time])
        #expect(await d72.writableParameters == [.autoPowerOff])
    }

    /// Bench 2026-12-30: the TH-D72A answers `RT yyyymmddhhmmss`
    /// (`RT 20261230101035`), and rigctl 4.7.2 `get_parm TIME` read 36629.
    @Test func d72TimeIsReadOnlyAndValidated() async throws {
        let (rig, mock) = try await connect(.Kenwood.thd72A)
        await mock.setResponse(for: Self.cr("RT"), response: Self.cr("RT 20261230101029"))
        let time = try await rig.parameter(.time)
        #expect(time == 36629)
        // The TH-D74's 12-digit layout, and an impossible hour, are refused.
        await mock.setResponse(for: Self.cr("RT"), response: Self.cr("RT 261230101029"))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.parameter(.time) }
        await mock.setResponse(for: Self.cr("RT"), response: Self.cr("RT 20261230251029"))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.parameter(.time) }
        await #expect(throws: RigError.self) { try await rig.setParameter(.time, value: 100) }
    }

    /// `\dump_state` capability masks against Hamlib model 2033 (bench
    /// 2026-12-30): func TSQL | AIP | TONE | ARO = 0x8430 (thd72.c:40-43), no
    /// RIT / XIT; get parm APO | TIME = 0x22 (thd72.c:51-52). The set mask
    /// stays 0x2: Hamlib declares TIME but thd72_set_parm refuses it.
    @Test(arguments: [RadioDefinition.Kenwood.thd72A, RadioDefinition.Kenwood.thd72])
    func d72DumpStateMasksMatchHamlib(radio: RadioDefinition) async throws {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        let functions = await handler.hamlibFunctionMasks()
        #expect(functions.get == 0x8430)
        #expect(functions.set == 0x8430)
        let parms = await handler.hamlibParameterMasks()
        #expect(parms.get == 0x22)
        #expect(parms.set == 0x2)
        #expect(await rig.capabilities.supportsRIT == false)
        #expect(await rig.capabilities.supportsXIT == false)
    }

    /// The other Kenwood handhelds and mobiles have no RIT / XIT in Hamlib
    /// either (no set_rit / set_xit; 2d459f237): `\dump_state` function masks
    /// are THD74_FUNC_ALL TSQL | TONE, THD75 that | VOX (thd74.c:44-47),
    /// TMD710_FUNC_GET / _SET (tmd710.c:101-115) and THF6 / THF7_FUNC_ALL
    /// ARO | LOCK | BC, set | TBURST (thf6a.c:39, 139; thf7.c:33, 133).
    @Test(arguments: [
        (RadioDefinition.Kenwood.thd74, UInt64(0x30), UInt64(0x30)),
        (.Kenwood.thd75, 0x38, 0x38),
        (.Kenwood.tmD710, 0x1009_8430, 0x3009_8430),
        (.Kenwood.tmV71, 0x1009_8430, 0x3009_8430),
        (.Kenwood.thF6A, 0x41_8000, 0x2041_8000),
        (.Kenwood.thF7E, 0x41_8000, 0x2041_8000),
    ])
    func handheldDumpStateFunctionMasksMatchHamlib(radio: RadioDefinition, get: UInt64, set: UInt64) async throws {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let masks = await RigctldCommandHandler(rigController: rig).hamlibFunctionMasks()
        #expect(masks.get == get, "\(radio.fullName) get 0x\(String(masks.get, radix: 16))")
        // Hamlib's set masks also carry TBURST (bit 29) on the TM and TH-F
        // models; the bridge does not serve the tone burst, so it is left out.
        let toneBurst: UInt64 = 1 << 29
        #expect(masks.set == set & ~toneBurst, "\(radio.fullName) set 0x\(String(masks.set, radix: 16))")
        #expect(await rig.capabilities.supportsRIT == false)
        #expect(await rig.capabilities.supportsXIT == false)
    }

    /// `get_parm` is an ARG_OUT command: the value alone, no `RPRT 0`
    /// (rigctl_parse.c:345). `?` lists the names in bit order, each followed
    /// by a space; `set_parm ?` has no output flag, so it ends `RPRT 0`.
    @Test func d72GetParmRepliesAsRigctld() async throws {
        let (rig, mock) = try await connect(.Kenwood.thd72A)
        let handler = RigctldCommandHandler(rigController: rig)
        await mock.setResponse(for: Self.cr("RT"), response: Self.cr("RT 20261230101331"))
        let time = await handler.handle(.getParm(name: "TIME"))
        #expect(RigctldWireFormat.format(time, request: nil, vfoMode: false) == "36811\n")
        let readable = await handler.handle(.getParm(name: "?"))
        #expect(RigctldWireFormat.format(readable, request: nil, vfoMode: false) == "APO TIME \n")
        let writable = await handler.handle(.setParm(name: "?", value: "0"))
        #expect(RigctldWireFormat.format(writable, request: nil, vfoMode: false) == "APO \nRPRT 0\n")
    }
}

/// TH-F6A / TH-F7E / TM-D710 / TM-V71 UP and DOWN (`thf6a_vfo_op`,
/// `thf7e_vfo_op`, `tmd710_vfo_op`): "UP" and "DW", nothing else.
@Suite struct HandheldVFOStepTests {

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }

    private func connect(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (rig, mock)
    }

    @Test(arguments: [RadioDefinition.Kenwood.thF6A, .Kenwood.thF7E, .Kenwood.tmD710, .Kenwood.tmV71])
    func stepsWithUPAndDW(radio: RadioDefinition) async throws {
        let (rig, mock) = try await connect(radio)
        #expect(radio.capabilities.supportedVFOOperations == [.stepUp, .stepDown])
        for (op, wire) in [(VFOOperation.stepUp, "UP"), (.stepDown, "DW")] {
            await mock.reset()
            await mock.setResponse(for: Self.cr(wire), response: Self.cr(wire))
            try await rig.performVFOOperation(op)
            #expect(await mock.recordedWrites == [Self.cr(wire)])
        }
    }

    @Test(arguments: [RadioDefinition.Kenwood.thF6A, .Kenwood.tmD710])
    func rejectedReplyFails(radio: RadioDefinition) async throws {
        let (rig, mock) = try await connect(radio)
        await mock.setResponse(for: Self.cr("UP"), response: Self.cr("?"))
        await #expect(throws: RigError.self) { try await rig.performVFOOperation(.stepUp) }
    }

    @Test func otherOperationsAreGatedBeforeWriting() async throws {
        let (rig, mock) = try await connect(.Kenwood.thF6A)
        for op in [VFOOperation.bandUp, .tune, .copyVFO, .memoryToVFO] {
            await #expect(throws: RigError.self) { try await rig.performVFOOperation(op) }
        }
        #expect(await mock.recordedWrites.isEmpty)
    }
}
