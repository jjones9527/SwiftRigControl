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
        #expect(get.returnCode == .notSupported)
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
    /// with 26 01 (IC-7300 included, as Hamlib flags RIG_TARGETABLE_MODE).
    @Test func ic7300SplitModeUsesUnselectedVFOSelector() async throws {
        let (rig, _, mock, address) = try await make(.Icom.ic7300())
        let set = frame(address, [0x26, 0x01, 0x01, 0x00, 0x01])
        await mock.setResponse(for: set, response: ack(address))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setSplitMode(mode: "USB", passband: nil)).returnCode == .ok)
        #expect(await mock.recordedWrites == [set])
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
        let writes = await mock.recordedWrites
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
        #expect(await mock.recordedWrites == [selection, set, selection, query])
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
        #expect(await mock.recordedWrites == [query, set])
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
