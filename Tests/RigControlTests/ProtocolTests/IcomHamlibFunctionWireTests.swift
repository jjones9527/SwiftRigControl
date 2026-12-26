import Foundation
import Testing
@testable import RigControl

/// Icom function and VFO-op bytes that differed from Hamlib `91e7b97`
/// (found with `Scripts/hamlib-set-matrix.py --tx`, 2026-10-30), and the
/// capabilities synced from Hamlib's caps by `Scripts/hamlib-caps-sync.py`.
@Suite struct IcomHamlibFunctionWireTests {

    private func make(_ radio: RadioDefinition) async throws -> (RigController, IcomCIVProtocol, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = await proto.transport as! MockSerialTransport
        await mock.reset()
        return (rig, proto, mock, await proto.civAddress)
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD])
    }

    private func ack(_ address: UInt8) -> Data {
        Data([0xFE, 0xFE, 0xE0, address, 0xFB, 0xFD])
    }

    /// Sends one operation and returns whether exactly `body` went out.
    private func sends(_ body: [UInt8], on radio: RadioDefinition,
                       _ operation: (IcomCIVProtocol) async throws -> Void) async throws -> Bool {
        let (_, proto, mock, address) = try await make(radio)
        await mock.setResponse(for: frame(address, body), response: ack(address))
        try await operation(proto)
        return await mock.recordedWrites.contains(frame(address, body))
    }

    // MARK: - Wire bytes

    @Test(arguments: [RadioDefinition.Icom.ic7300(), .Icom.icR8600()])
    func preampReadUsesStatusByteAndChecksFrame(radio: RadioDefinition) async throws {
        let (_, proto, mock, address) = try await make(radio)
        let query = frame(address, [0x16, 0x02])
        for stage: UInt8 in 0...1 {
            await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x02, stage, 0xFD]))
            #expect(try await proto.getPreamp() == stage)
        }
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x03, 0x01, 0xFD]))
        await #expect(throws: RigError.invalidResponse) { try await proto.getPreamp() }
    }

    @Test func icr8600PreampRejectsSecondStage() async throws {
        let (_, proto, mock, address) = try await make(.Icom.icR8600())
        await #expect(throws: RigError.self) { try await proto.setPreamp(2) }
        #expect(await mock.recordedWrites.isEmpty)
        let query = frame(address, [0x16, 0x02])
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x02, 0x02, 0xFD]))
        await #expect(throws: RigError.invalidResponse) { try await proto.getPreamp() }
    }

    @Test func icr8600AttenuatorUsesDocumentedStages() async throws {
        let (_, proto, mock, address) = try await make(.Icom.icR8600())
        let query = frame(address, [0x11])
        for (value, code) in [(0, UInt8(0)), (10, 0x10), (20, 0x20), (30, 0x30)] {
            let set = frame(address, [0x11, code])
            await mock.setResponse(for: set, response: ack(address))
            await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x11, code, 0xFD]))
            try await proto.setAttenuator(value)
            #expect(try await proto.getAttenuator() == value)
        }
        let count = await mock.recordedWrites.count
        await #expect(throws: RigError.self) { try await proto.setAttenuator(6) }
        #expect(await mock.recordedWrites.count == count)
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x11, 0x06, 0xFD]))
        await #expect(throws: RigError.invalidResponse) { try await proto.getAttenuator() }
    }

    @Test func icomBooleanFunctionReadbacksDecodeCIvPayload() async throws {
        let (_, proto, mock, address) = try await make(.Icom.ic7300())
        for subcommand: UInt8 in [0x22, 0x40, 0x41, 0x42, 0x43, 0x44, 0x46] {
            let query = frame(address, [0x16, subcommand])
            await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x16, subcommand, 0x01, 0xFD]))
        }
        #expect(try await proto.getNoiseBlankerState())
        #expect(try await proto.getNoiseReductionState())
        #expect(try await proto.getAutoNotch())
        #expect(try await proto.getRepeaterTone())
        #expect(try await proto.getToneSquelch())
        #expect(try await proto.getSpeechCompressor())
        #expect(try await proto.getVOX())
        let query = frame(address, [0x16, 0x22])
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x22, 0x02, 0xFD]))
        await #expect(throws: RigError.invalidResponse) { try await proto.getNoiseBlankerState() }
    }

    @Test(arguments: [RadioDefinition.Icom.ic705(), .Icom.ic7300(), .Icom.ic7300MK2(), .Icom.ic7610(), .Icom.ic7760(), .Icom.ic905(), .Icom.ic9700(), .Icom.icR8600()])
    func overflowStatusIsReadOnlyAndValidatesReply(radio: RadioDefinition) async throws {
        let (rig, _, mock, address) = try await make(radio)
        let handler = RigctldCommandHandler(rigController: rig)
        let subcommand: UInt8 = radio.model == "IC-R8600" ? 0x18 : 0x07
        let query = frame(address, [0x15, subcommand])
        for value: UInt8 in 0...1 {
            await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x15, subcommand, value, 0xFD]))
            #expect(await handler.handle(.getFunc(name: "OVF_STATUS")).formatDefault() == "\(value)\n")
        }
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x15, subcommand, 0x02, 0xFD]))
        #expect(await handler.handle(.getFunc(name: "OVF_STATUS")).returnCode != .ok)
        #expect(await handler.handle(.setFunc(name: "OVF_STATUS", enabled: true)).returnCode != .ok)
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.get & (UInt64(1) << 47) != 0 && masks.set & (UInt64(1) << 47) == 0)
        #expect(await mock.recordedWrites == [query, query, query])
    }

    @Test func overflowStatusIsNotAdvertisedOnUnsupportedModel() async throws {
        let (rig, _, mock, _) = try await make(.Icom.ic7100())
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.getFunc(name: "OVF_STATUS")).returnCode != .ok)
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.get & (UInt64(1) << 47) == 0)
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test(arguments: [RadioDefinition.Icom.ic746(), .Icom.ic746PRO(), .Icom.ic7400(), .Icom.ic756PRO(), .Icom.ic756PROII(), .Icom.ic756PROIII()])
    func rttyFilterUsesItsCIvFunction(radio: RadioDefinition) async throws {
        let (rig, _, mock, address) = try await make(radio)
        let handler = RigctldCommandHandler(rigController: rig)
        let set = frame(address, [0x16, 0x49, 0x01])
        let query = frame(address, [0x16, 0x49])
        await mock.setResponse(for: set, response: ack(address))
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x49, 0x01, 0xFD]))
        #expect(await handler.handle(.setFunc(name: "RF", enabled: true)).returnCode == .ok)
        #expect(await handler.handle(.getFunc(name: "RF")).formatDefault() == "1\n")
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x49, 0x02, 0xFD]))
        #expect(await handler.handle(.getFunc(name: "RF")).returnCode != .ok)
        #expect(await mock.recordedWrites == [set, query, query])
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.get & (UInt64(1) << 14) != 0 && masks.set & (UInt64(1) << 14) != 0)
    }

    @Test func rttyFilterRejectsUnsupportedIcomBeforeIO() async throws {
        let (_, proto, mock, _) = try await make(.Icom.ic705())
        await #expect(throws: RigError.self) { try await proto.setFunction(.rttyFilter, enabled: true) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func icr75CWReceivePitchUsesSetModeCommand() async throws {
        let (rig, _, mock, address) = try await make(.Icom.icR75())
        let handler = RigctldCommandHandler(rigController: rig)
        let set = frame(address, [0x1A, 0x02, 0x10, 0x06, 0x00])
        let query = frame(address, [0x1A, 0x02, 0x10])
        await mock.setResponse(for: set, response: ack(address))
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x1A, 0x02, 0x10, 0x06, 0x00, 0xFD]))
        #expect(await handler.handle(.setLevel(name: "CWPITCH", value: "600")).returnCode == .ok)
        #expect(await handler.handle(.getLevel(name: "CWPITCH")).formatDefault() == "600\n")
        let count = await mock.recordedWrites.count
        #expect(await handler.handle(.setLevel(name: "CWPITCH", value: "901")).returnCode != .ok)
        #expect(await mock.recordedWrites.count == count)
        #expect(await mock.recordedWrites == [set, query])
    }

    @Test func ic703BreakInUsesDocumentedThreeModes() async throws {
        let (rig, _, mock, address) = try await make(.Icom.ic703())
        let handler = RigctldCommandHandler(rigController: rig)
        let query = frame(address, [0x16, 0x47])
        for (name, mode) in [("SBKIN", UInt8(1)), ("FBKIN", UInt8(2))] {
            let set = frame(address, [0x16, 0x47, mode])
            await mock.setResponse(for: set, response: ack(address))
            await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x47, mode, 0xFD]))
            #expect(await handler.handle(.setFunc(name: name, enabled: true)).returnCode == .ok)
            #expect(await handler.handle(.getFunc(name: name)).formatDefault() == "1\n")
        }
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.get & (UInt64(3) << 6) == (UInt64(3) << 6))
        #expect(masks.set & (UInt64(3) << 6) == (UInt64(3) << 6))
    }

    @Test func radioWithoutKeyerDoesNotAdvertiseKeyerFunctions() async throws {
        let (rig, _, _, _) = try await make(.Icom.ic706MKIIG())
        let handler = RigctldCommandHandler(rigController: rig)
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.get & (UInt64(3) << 6) == 0)
        #expect(masks.set & (UInt64(3) << 6) == 0)
        let levels = await handler.hamlibLevelMasks()
        #expect(levels.get & (UInt64(1) << 14) == 0)
        #expect(levels.set & (UInt64(1) << 14) == 0)
    }

    /// The library keeps the IC-703's CW pitch (`14 09`); the bridge answers
    /// as rigctld does, since Hamlib's IC-703 caps declare neither CWPITCH nor
    /// KEYSPD: `L` is -11 and `l` is -1, before any I/O
    /// (`rigctl_parse.c:4398-4407`, `4505-4514` at ba5c3640c).
    @Test func ic703CWKeyerPitchAndSpeedUseCIvLevels() async throws {
        let (rig, _, mock, address) = try await make(.Icom.ic703())
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setLevel(name: "CWPITCH", value: "600")).returnCode == .notSupported)
        #expect(await handler.handle(.getLevel(name: "KEYSPD")).returnCode == .invalidParam)
        #expect(await mock.recordedWrites.isEmpty)
        let pitch = frame(address, [0x14, 0x09, 0x01, 0x28])
        await mock.setResponse(for: pitch, response: ack(address))
        try await rig.setCWPitch(CWPitch(hz: 600))
        #expect(await mock.recordedWrites == [pitch])
    }

    @Test(arguments: [RadioDefinition.Icom.icR8600(), .Icom.icR9500()])
    func receiverCWPitchUsesLevelCommand(radio: RadioDefinition) async throws {
        let (rig, _, mock, address) = try await make(radio)
        let handler = RigctldCommandHandler(rigController: rig)
        let set = frame(address, [0x14, 0x09, 0x01, 0x28])
        let query = frame(address, [0x14, 0x09])
        await mock.setResponse(for: set, response: ack(address))
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x14, 0x09, 0x01, 0x28, 0xFD]))
        #expect(await handler.handle(.setLevel(name: "CWPITCH", value: "600")).returnCode == .ok)
        #expect(await handler.handle(.getLevel(name: "CWPITCH")).formatDefault() == "601\n")
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x14, 0x09, 0x02, 0x56, 0xFD]))
        #expect(await handler.handle(.getLevel(name: "CWPITCH")).returnCode != .ok)
        #expect(await mock.recordedWrites == [set, query, query])
    }

    @Test func icr30AttenuatorUsesDocumentedStages() async throws {
        let (rig, proto, mock, address) = try await make(.Icom.icR30())
        let handler = RigctldCommandHandler(rigController: rig)
        let query = frame(address, [0x11])
        for (value, code) in [(0, UInt8(0x00)), (15, 0x15), (30, 0x30), (45, 0x45)] {
            let set = frame(address, [0x11, code])
            await mock.setResponse(for: set, response: ack(address))
            #expect(await handler.handle(.setLevel(name: "ATT", value: String(value))).returnCode == .ok)
            await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x11, code, 0xFD]))
            #expect(try await proto.getAttenuator() == value)
        }
        let before = await mock.recordedWrites.count
        #expect(await handler.handle(.setLevel(name: "ATT", value: "35")).returnCode != .ok)
        #expect(await mock.recordedWrites.count == before)
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x11, 0x35, 0xFD]))
        await #expect(throws: RigError.invalidResponse) { try await proto.getAttenuator() }
    }

    @Test func originalID52SupportsDigitalSquelch() async throws {
        let (rig, _, mock, address) = try await make(.Icom.id52())
        let handler = RigctldCommandHandler(rigController: rig)
        let set = frame(address, [0x16, 0x5B, 0x02])
        await mock.setResponse(for: set, response: ack(address))
        #expect(await handler.handle(.setFuncValue(name: "DSQL", value: 2)).returnCode == .ok)
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.set & (UInt64(1) << 39) != 0 && masks.get & (UInt64(1) << 39) != 0)
        #expect(await mock.recordedWrites == [set])
    }

    @Test func digitalSquelchPreservesAllThreeModesThroughRigctld() async throws {
        let (rig, _, mock, address) = try await make(.Icom.icR8600())
        let handler = RigctldCommandHandler(rigController: rig)
        let parser = RigctldCommandParser()
        let query = frame(address, [0x16, 0x5B])
        for value in 0...2 {
            let set = frame(address, [0x16, 0x5B, UInt8(value)])
            await mock.setResponse(for: set, response: ack(address))
            let command = try parser.parse("U DSQL \(value)")
            #expect(await handler.handle(command).returnCode == .ok)
            await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x5B, UInt8(value), 0xFD]))
            let read = await handler.handle(try parser.parse("u DSQL"))
            #expect(read.formatDefault() == "\(value)\n")
        }
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.set & (UInt64(1) << 39) != 0 && masks.get & (UInt64(1) << 39) != 0)
        let before = await mock.recordedWrites.count
        #expect(await handler.handle(try parser.parse("\\set_func DSQL 3")).returnCode != .ok)
        #expect(await mock.recordedWrites.count == before)
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x5B, 0x03, 0xFD]))
        #expect(await handler.handle(try parser.parse("u DSQL")).returnCode != .ok)
        let (otherRig, _, otherMock, _) = try await make(.Icom.ic7300())
        let otherHandler = RigctldCommandHandler(rigController: otherRig)
        let otherMasks = await otherHandler.hamlibFunctionMasks()
        #expect(otherMasks.set & (UInt64(1) << 39) == 0)
        #expect(await otherHandler.handle(try parser.parse("U DSQL 2")).returnCode != .ok)
        #expect(await otherMock.recordedWrites.isEmpty)
    }

    @Test func icr8600AIPControlsIPPlusThroughBridge() async throws {
        let (rig, proto, mock, address) = try await make(.Icom.icR8600())
        let handler = RigctldCommandHandler(rigController: rig)
        let set = frame(address, [0x1A, 0x07, 0x01])
        let query = frame(address, [0x1A, 0x07])
        await mock.setResponse(for: set, response: ack(address))
        #expect(await handler.handle(.setFunc(name: "AIP", enabled: true)).returnCode == .ok)
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x1A, 0x07, 0x01, 0xFD]))
        #expect(try await proto.getFunction(.advancedInterceptionPoint))
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x1A, 0x07, 0x02, 0xFD]))
        await #expect(throws: RigError.invalidResponse) { try await proto.getFunction(.advancedInterceptionPoint) }
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.set & (UInt64(1) << 10) != 0 && masks.get & (UInt64(1) << 10) != 0)
        #expect(await mock.recordedWrites == [set, query, query])
        let (_, other, otherMock, _) = try await make(.Icom.ic910H())
        await #expect(throws: RigError.self) { try await other.setFunction(.advancedInterceptionPoint, enabled: true) }
        #expect(await otherMock.recordedWrites.isEmpty)
    }

    @Test func dcsSquelchUses16_4BThroughBridge() async throws {
        let (rig, proto, mock, address) = try await make(.Icom.icR30())
        let handler = RigctldCommandHandler(rigController: rig)
        let setFrame = frame(address, [0x16, 0x4B, 0x01])
        await mock.setResponse(for: setFrame, response: ack(address))
        let result = await handler.handle(.setFunc(name: "CSQL", enabled: true))
        #expect(result.returnCode == .ok)
        let query = frame(address, [0x16, 0x4B])
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x4B, 0x01, 0xFD]))
        #expect(try await proto.getFunction(.dcsSquelch))
        let masks = await handler.hamlibFunctionMasks()
        #expect(masks.set & (UInt64(1) << 33) != 0 && masks.get & (UInt64(1) << 33) != 0)
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x4B, 0x02, 0xFD]))
        await #expect(throws: RigError.invalidResponse) { try await proto.getFunction(.dcsSquelch) }
    }

    @Test func voiceSquelchIs16_4C() async throws {
        // icom_defs.h:334 S_FUNC_VSC 0x4C; we sent 0x4D.
        #expect(try await sends([0x16, 0x4C, 0x01], on: .Icom.ic7300()) {
            try await $0.setFunction(.voiceSquelch, enabled: true)
        })
    }

    @Test func dualWatchIs07C1ExceptOnThe9100Family() async throws {
        // icom.c:7290-7303.
        #expect(try await sends([0x07, 0xC1], on: .Icom.ic7600()) {
            try await $0.setFunction(.dualWatch, enabled: true)
        })
        #expect(try await sends([0x07, 0xC0], on: .Icom.ic7600()) {
            try await $0.setFunction(.dualWatch, enabled: false)
        })
        #expect(try await sends([0x16, 0x59, 0x01], on: .Icom.ic9700()) {
            try await $0.setFunction(.dualWatch, enabled: true)
        })
    }

    @Test func ic7760HasDualWatchAndNoVoiceSquelch() async throws {
        // Hamlib 48c24e2 and 43107cd, checked there against a radio.
        let functions = RadioDefinition.Icom.ic7760().capabilities.supportedFunctions
        #expect(functions.contains(.dualWatch))
        #expect(!functions.contains(.voiceSquelch))
        #expect(try await sends([0x07, 0xC1], on: .Icom.ic7760()) {
            try await $0.setFunction(.dualWatch, enabled: true)
        })
    }

    @Test func ic7760ScopeOnOffIs2710() async throws {
        // RIG_FUNC_SCOPE is declared by Hamlib's ic7760.c, as on the IC-7610.
        #expect(try await sends([0x27, 0x10, 0x01], on: .Icom.ic7760()) {
            try await $0.setFunction(.scope, enabled: true)
        })
    }

    @Test func satelliteModeOnTheIC910HIs1A07() async throws {
        // icom.c:7312-7323 S_MEM_SATMODE910.
        #expect(try await sends([0x1A, 0x07, 0x01], on: .Icom.ic910H()) {
            try await $0.setFunction(.satelliteMode, enabled: true)
        })
        #expect(try await sends([0x16, 0x5A, 0x01], on: .Icom.ic9700()) {
            try await $0.setFunction(.satelliteMode, enabled: true)
        })
    }

    @Test func copyIsMainEqualsSubOnMainSubRadios() async throws {
        // icom.c:8773-8791: S_SUBTOMAIN without A/B VFOs, S_BTOA with them.
        #expect(try await sends([0x07, 0xB1], on: .Icom.ic7600()) {
            try await $0.performVFOOperation(.copyVFO)
        })
        #expect(try await sends([0x07, 0xB1], on: .Icom.ic7851()) {
            try await $0.performVFOOperation(.copyVFO)
        })
        #expect(try await sends([0x07, 0xA0], on: .Icom.ic7300()) {
            try await $0.performVFOOperation(.copyVFO)
        })
        #expect(try await sends([0x07, 0xA0], on: .Icom.ic7700()) {
            try await $0.performVFOOperation(.copyVFO)
        })
    }

    // MARK: - Capabilities synced from Hamlib

    @Test func ic7300AdvertisesWhatHamlibLists() {
        // IC7300_LEVELS / IC7300_SCAN_OPS (ic7300.c:52, :109).
        let caps = RadioDefinition.Icom.ic7300().capabilities
        #expect(caps.supportsCWKeyer && caps.supportsSendCW)
        #expect(caps.supportsSWRMeter && caps.supportsALCMeter && caps.supportsRFPowerMeter)
        #expect(caps.supportsCompMeter && caps.supportsVoltageMeter && caps.supportsCurrentMeter)
        #expect(caps.supportsVFOScan && caps.supportsMemoryScan && caps.supportsProgrammedScan)
        #expect(caps.preampLevels == [1, 2])
    }

    @Test func preampListsComeFromHamlib() {
        #expect(RadioDefinition.Icom.ic7600().capabilities.preampLevels == [10, 16])
        #expect(RadioDefinition.Icom.ic7610().capabilities.preampLevels == [12, 20])
        #expect(RadioDefinition.Xiegu.g90.capabilities.preampLevels == [10])
    }

    @Test func swrMeterReadsThroughRigctld() async throws {
        // Was RPRT -11 because supportsSWRMeter was false.
        let (rig, _, mock, address) = try await make(.Icom.ic7300())
        await mock.setResponse(for: frame(address, [0x15, 0x12]),
                               response: Data([0xFE, 0xFE, 0xE0, address, 0x15, 0x12, 0x00, 0x48, 0xFD]))
        let response = await RigctldCommandHandler(rigController: rig).handle(.getLevel(name: "SWR"))
        #expect(response.returnCode == .ok)
        #expect(await mock.recordedWrites.contains(frame(address, [0x15, 0x12])))
    }

    @Test func originalIC706RejectsPreampCATWithoutWriting() async throws {
        let (rig, proto, mock, _) = try await make(.Icom.ic706())
        #expect(await rig.capabilities.preampLevels.isEmpty)
        await #expect(throws: RigError.self) { try await proto.setPreamp(1) }
        await #expect(throws: RigError.self) { _ = try await proto.getPreamp() }
        let handler = RigctldCommandHandler(rigController: rig)
        let set = await handler.handle(.setLevel(name: "PREAMP", value: "1"))
        let get = await handler.handle(.getLevel(name: "PREAMP"))
        #expect(set.returnCode == .notSupported)
        #expect(get.returnCode == .invalidParam)        // rigctld: not in has_get_level
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func ic706MKIIGRetainsPreampCAT() async throws {
        #expect(RadioDefinition.Icom.ic706MKIIG().capabilities.preampLevels == [10])
        #expect(try await sends([0x16, 0x02, 0x01], on: .Icom.ic706MKIIG()) {
            try await $0.setPreamp(1)
        })
    }

    @Test func ic7100AntennaSelectionDoesNotSendCommand() async throws {
        let (_, proto, mock, _) = try await make(.Icom.ic7100())
        await #expect(throws: RigError.self) { try await proto.selectAntenna(2) }
        await #expect(throws: RigError.self) { _ = try await proto.getAntenna() }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func icr30AntennaSelectionAndReadback() async throws {
        let (rig, proto, mock, address) = try await make(.Icom.icR30())
        let set = frame(address, [0x12, 0x01])
        let query = frame(address, [0x12])
        await mock.setResponse(for: set, response: ack(address))
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x12, 0x01, 0xFD]))
        try await proto.selectAntenna(2)
        #expect(try await proto.getAntenna() == 2)
        #expect(await mock.recordedWrites == [set, query])
        #expect(await rig.capabilities.antennaCount == 2)
    }

    @Test func icr30RejectsInvalidAntennaReply() async throws {
        let (_, proto, mock, address) = try await make(.Icom.icR30())
        await mock.setResponse(for: frame(address, [0x12]), response: Data([0xFE, 0xFE, 0xE0, address, 0x12, 0x02, 0xFD]))
        await #expect(throws: RigError.self) { _ = try await proto.getAntenna() }
    }

    @Test(arguments: [RadioDefinition.Icom.ic7600(), .Icom.ic7610()])
    func icomAntennaReadAndSelectionPreserveRXOption(radio: RadioDefinition) async throws {
        let (_, proto, mock, address) = try await make(radio)
        let query = frame(address, [0x12])
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x12, 0x00, 0x01, 0xFD]))
        let set = frame(address, [0x12, 0x01, 0x01])
        await mock.setResponse(for: set, response: ack(address))
        #expect(try await proto.getAntenna() == 1)
        try await proto.selectAntenna(2)
        #expect(await mock.recordedWrites == [query, query, set])
    }

    @Test(arguments: [RadioDefinition.Icom.ic7600(), .Icom.ic7610()])
    func rigctldIcomReadsAndSetsRXAntennaOption(radio: RadioDefinition) async throws {
        let (rig, _, mock, address) = try await make(radio)
        let query = frame(address, [0x12])
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x12, 0x00, 0x01, 0xFD]))
        let set = frame(address, [0x12, 0x01, 0x00])
        await mock.setResponse(for: set, response: ack(address))
        let handler = RigctldCommandHandler(rigController: rig)
        let get = await handler.handle(.getAntenna(antenna: 0))
        #expect(get.formatDefault().hasPrefix("ANT1\n1\nANT1\nANT2\n"))
        let result = await handler.handle(.setAntenna(antenna: 2, option: 0))
        #expect(result.returnCode == .ok)
        #expect(await mock.recordedWrites == [query, set])
        let invalid = await handler.handle(.setAntenna(antenna: 1, option: 2))
        #expect(invalid.returnCode != .ok)
        #expect(await mock.recordedWrites == [query, set])
    }

    @Test(arguments: [RadioDefinition.Icom.ic7600(), .Icom.ic7610()])
    func icomRejectsMalformedAntennaOptionWithoutSetting(radio: RadioDefinition) async throws {
        let (_, proto, mock, address) = try await make(radio)
        let query = frame(address, [0x12])
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x12, 0x00, 0x02, 0xFD]))
        await #expect(throws: RigError.self) { try await proto.selectAntenna(2) }
        #expect(await mock.recordedWrites == [query])
    }

    /// icom_set_split_mode: targetable radios address the unselected VFO
    /// with 26 01 (IC-7300 included, as Hamlib flags RIG_TARGETABLE_MODE),
    /// after split on (`0F 01`, rig_set_split_mode; RigctldCommandHandler+SplitRouting).
    @Test func ic7300SplitModeUsesUnselectedVFOSelector() async throws {
        let (rig, _, mock, address) = try await make(.Icom.ic7300())
        let set = frame(address, [0x26, 0x01, 0x01, 0x00, 0x01])
        await mock.setResponse(for: set, response: ack(address))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setSplitMode(mode: "USB", passband: nil)).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame(address, [0x0F, 0x01]), set])
    }

    /// Non-targetable radios without no_xchg swap with XCHG (07 B0), set the
    /// mode, and swap back.
    @Test func ic7600SplitModeExchangesAndRestores() async throws {
        let (rig, _, mock, address) = try await make(.Icom.ic7600())
        let xchg = frame(address, [0x07, 0xB0])
        let selection = frame(address, [0x07, 0xD2])
        await mock.setResponse(for: selection, response: Data([0xFE, 0xFE, 0xE0, address, 0x07, 0xD2, 0x00, 0xFD]))
        await mock.setResponse(for: xchg, response: ack(address))
        let handler = RigctldCommandHandler(rigController: rig)
        _ = await handler.handle(.setSplitMode(mode: "USB", passband: nil))
        let all = await mock.recordedWrites
        #expect(all.first == frame(address, [0x0F, 0x01]))  // split on first
        let writes = Array(all.dropFirst())
        #expect(writes.first == selection)
        #expect(writes.dropFirst().first == xchg)
        #expect(writes.last == xchg)
        #expect(writes.count > 2)
    }

    @Test func ic7600SplitModeRestoresAfterARejectedMode() async throws {
        let (_, proto, mock, address) = try await make(.Icom.ic7600())
        let xchg = frame(address, [0x07, 0xB0])
        await mock.setResponse(for: xchg, response: ack(address))
        // Learn the mode frames from a successful run, then NAK them.
        try await proto.setSplitMode(.usb)
        let modeFrames = await mock.recordedWrites.filter { $0 != xchg }
        await mock.reset()
        await mock.setResponse(for: xchg, response: ack(address))
        for modeFrame in modeFrames {
            await mock.setResponse(for: modeFrame, response: Data([0xFE, 0xFE, 0xE0, address, 0xFA, 0xFD]))
        }
        await #expect(throws: RigError.self) { try await proto.setSplitMode(.usb) }
        let writes = await mock.recordedWrites
        #expect(writes.first == xchg)
        #expect(writes.last == xchg)
    }

    @Test(arguments: [RadioDefinition.Icom.ic7100(), .Xiegu.g90])
    func splitModeEitherRestoresOrRefusesBeforeIO(radio: RadioDefinition) async throws {
        let (rig, proto, mock, _) = try await make(radio)
        let response = await RigctldCommandHandler(rigController: rig).handle(.setSplitMode(mode: "USB", passband: nil))
        let writes = await mock.recordedWrites
        if await proto.supportsSplitModeTargeting {
            #expect(!writes.isEmpty)
        } else {
            #expect(response.returnCode == .notSupported)
            #expect(writes.isEmpty)
        }
    }

    @Test func ic7610SplitModeDirectlyTargetsSubReceiver() async throws {
        let (rig, _, mock, address) = try await make(.Icom.ic7610())
        let set = frame(address, [0x26, 0x01, 0x01, 0x01, 0x01])
        let query = frame(address, [0x26, 0x01])
        let selection = frame(address, [0x07, 0xD2])
        await mock.setResponse(for: selection, response: Data([0xFE, 0xFE, 0xE0, address, 0x07, 0xD2, 0x00, 0xFD]))
        await mock.setResponse(for: set, response: ack(address))
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x26, 0x01, 0x01, 0x01, 0x01, 0xFD]))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setSplitMode(mode: "PKTUSB", passband: nil)).returnCode == .ok)
        #expect(await handler.handle(.getSplitMode).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame(address, [0x0F, 0x01]), selection, set, selection, query])
    }

    @Test func ic7610SplitModeTargetsMainWhenSubIsSelected() async throws {
        let (_, proto, mock, address) = try await make(.Icom.ic7610())
        let set = frame(address, [0x26, 0x00, 0x01, 0x00, 0x01])
        await mock.setResponse(for: set, response: ack(address))
        try await proto.setSplitMode(.usb, selectedVFO: .b)
        #expect(await mock.recordedWrites == [set])
    }

    @Test func ic7610ReadsFrontPanelReceiverBeforeSplitMode() async throws {
        let (rig, _, mock, address) = try await make(.Icom.ic7610())
        let query = frame(address, [0x07, 0xD2])
        let reply = Data([0xFE, 0xFE, 0xE0, address, 0x07, 0xD2, 0x01, 0xFD])
        let set = frame(address, [0x26, 0x00, 0x01, 0x00, 0x01])
        await mock.setResponse(for: query, response: reply)
        await mock.setResponse(for: set, response: ack(address))
        let response = await RigctldCommandHandler(rigController: rig).handle(.setSplitMode(mode: "USB", passband: nil))
        #expect(response.returnCode == .ok)
        #expect(await mock.recordedWrites == [frame(address, [0x0F, 0x01]), query, set])
    }

    /// With Sub selected and split on, a Main/Sub radio transmits on Main.
    @Test(arguments: [(UInt8(0x01), VFO.main), (UInt8(0x00), VFO.sub)])
    func ic7600TransmitVFOIsOppositeTheFrontPanelReceiver(band: UInt8, expected: VFO) async throws {
        let (rig, _, mock, address) = try await make(.Icom.ic7600())
        await mock.setResponse(for: frame(address, [0x07, 0xD2]),
                               response: Data([0xFE, 0xFE, 0xE0, address, 0x07, 0xD2, band, 0xFD]))
        await mock.setResponse(for: frame(address, [0x0F]), response: Data([0xFE, 0xFE, 0xE0, address, 0x0F, 0x01, 0xFD]))
        #expect(try await rig.rigctldTransmitVFO() == expected)
    }

    /// The IC-7760 answers 07 D2 like the other Main/Sub-only models.
    @Test func ic7760ReadsReceiverSelection() async throws {
        let (rig, _, mock, address) = try await make(.Icom.ic7760())
        await mock.setResponse(for: frame(address, [0x07, 0xD2]),
                               response: Data([0xFE, 0xFE, 0xE0, address, 0x07, 0xD2, 0x01, 0xFD]))
        #expect(try await rig.currentVFO() == .sub)
    }

    @Test func ic7610RejectedDirectModeDoesNotSwitchReceiver() async throws {
        let (_, proto, mock, address) = try await make(.Icom.ic7610())
        let set = frame(address, [0x26, 0x01, 0x01, 0x00, 0x01])
        await mock.setResponse(for: set, response: Data([0xFE, 0xFE, 0xE0, address, 0xFA, 0xFD]))
        await #expect(throws: RigError.self) { try await proto.setMode(.usb, vfo: .sub) }
        #expect(await mock.recordedWrites == [set])
    }

    @Test func ic7610RejectsWrongReceiverModeReply() async throws {
        let (_, proto, mock, address) = try await make(.Icom.ic7610())
        let query = frame(address, [0x26, 0x01])
        await mock.setResponse(for: query, response: Data([0xFE, 0xFE, 0xE0, address, 0x26, 0x00, 0x01, 0x00, 0x01, 0xFD]))
        await #expect(throws: RigError.self) { _ = try await proto.getMode(vfo: .b) }
        #expect(await mock.recordedWrites == [query])
    }

    @Test func preampDBReachesTheIC7600() async throws {
        let (rig, _, mock, address) = try await make(.Icom.ic7600())
        await mock.setResponse(for: frame(address, [0x16, 0x02, 0x02]), response: ack(address))
        let response = await RigctldCommandHandler(rigController: rig).handle(.setLevel(name: "PREAMP", value: "16"))
        #expect(response.returnCode == .ok)
        #expect(await mock.recordedWrites.contains(frame(address, [0x16, 0x02, 0x02])))   // matches Hamlib
    }
}
