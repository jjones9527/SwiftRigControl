import Foundation
import Testing
@testable import RigControl

/// Mock wire tests for the model-specific IC-9700, IC-7600 and IC-7100
/// extensions (project review 2026-12-08, T1), which only the env-gated
/// hardware suites reached. Each row is one public method: the CI-V body it
/// must send, the reply the mock returns, and the value it must decode.
/// Sub-commands are checked against Hamlib `icom_defs.h` (S_FUNC_*, S_LVL_*,
/// S_MEM_DUALMODE 0x59, S_MEM_SATMODE 0x5A, S_DUAL_ON/OFF 0xC1/0xC0).
/// Mock-tested only.
@Suite struct IcomModelExtensionWireTests {

    struct Row: Sendable, CustomTestStringConvertible {
        let name: String
        let sent: [UInt8]
        let reply: [UInt8]
        let expected: String
        let call: @Sendable (IcomCIVProtocol) async throws -> String
        var testDescription: String { name }
    }

    /// A set: the mock answers FB.
    static func set(_ name: String, _ sent: [UInt8], _ call: @escaping @Sendable (IcomCIVProtocol) async throws -> Void) -> Row {
        Row(name: name, sent: sent, reply: [0xFB], expected: "()") { try await call($0); return "()" }
    }

    /// A read: the mock answers `reply`, which must decode to `expected`.
    static func get<T>(_ name: String, _ sent: [UInt8], _ reply: [UInt8], _ expected: T,
                       _ call: @escaping @Sendable (IcomCIVProtocol) async throws -> T) -> Row {
        Row(name: name, sent: sent, reply: reply, expected: "\(expected)") { "\(try await call($0))" }
    }

    private func run(_ radio: RadioDefinition, _ row: Row) async throws {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        let address = await proto.civAddress
        await mock.reset()
        let sent = Data([0xFE, 0xFE, address, 0xE0] + row.sent + [0xFD])
        await mock.setResponse(for: sent, response: Data([0xFE, 0xFE, 0xE0, address] + row.reply + [0xFD]))
        #expect(try await row.call(proto) == row.expected)
        let writes = await mock.recordedWrites
        #expect(writes.last == sent, "\(writes.map { $0.map { String(format: "%02X", $0) }.joined(separator: " ") })")
    }

    // MARK: - IC-9700

    static let ic9700: [Row] = [
        set("scan programmed", [0x0E, 0x12]) { try await $0.startProgrammedScanIC9700() },
        set("scan memory", [0x0E, 0x22]) { try await $0.startMemoryScanIC9700() },
        set("scan select memory", [0x0E, 0x23]) { try await $0.startSelectMemoryScanIC9700() },
        set("select memory", [0x0E, 0xB1]) { try await $0.setSelectMemoryIC9700() },
        set("non-select memory", [0x0E, 0xB0]) { try await $0.setNonSelectMemoryIC9700() },
        set("attenuator", [0x11, 0x10]) { try await $0.setAttenuatorIC9700(0x10) },
        get("attenuator", [0x11], [0x11, 0x10], UInt8(0x10)) { try await $0.getAttenuatorIC9700() },
        set("preamp", [0x16, 0x02, 0x01]) { try await $0.setPreampIC9700(1) },
        get("preamp", [0x16, 0x02], [0x16, 0x02, 0x01], UInt8(1)) { try await $0.getPreampIC9700() },
        set("announce all", [0x13, 0x00]) { try await $0.announceFrequencyModeAndSignalIC9700() },
        set("announce freq", [0x13, 0x01]) { try await $0.announceFrequencyAndSignalIC9700() },
        set("announce mode", [0x13, 0x02]) { try await $0.announceModeIC9700() },
        set("satellite on", [0x16, 0x5A, 0x01]) { try await $0.setSatelliteModeIC9700(true) },
        get("satellite", [0x16, 0x5A], [0x16, 0x5A, 0x01], true) { try await $0.getSatelliteModeIC9700() },
        set("exchange bands", [0x07, 0xB0]) { try await $0.exchangeBandsIC9700() },
        set("equalize bands", [0x07, 0xB1]) { try await $0.equalizeBandsIC9700() },
        set("dualwatch on", [0x16, 0x59, 0x01]) { try await $0.setDualwatchIC9700(true) },
        get("dualwatch", [0x16, 0x59], [0x16, 0x59, 0x00], false) { try await $0.getDualwatchIC9700() },
        get("VFO frequency", [0x25, 0x00], [0x25, 0x00, 0x00, 0x00, 0x50, 0x45, 0x01], UInt64(145_500_000)) {
            try await $0.readVFOFrequencyIC9700(0x00)
        },
        get("squelch status", [0x15, 0x01], [0x15, 0x01, 0x01], true) { try await $0.getSquelchStatusIC9700() },
        get("PO meter", [0x15, 0x11], [0x15, 0x11, 0x01, 0x28], UInt8(128)) { try await $0.getPOMeterLevelIC9700() },
        set("AGC", [0x16, 0x12, 0x02]) { try await $0.setAGCIC9700(2) },
        get("AGC", [0x16, 0x12], [0x16, 0x12, 0x03], UInt8(3)) { try await $0.getAGCIC9700() },
        set("monitor on", [0x16, 0x45, 0x01]) { try await $0.setMonitorIC9700(true) },
        get("monitor", [0x16, 0x45], [0x16, 0x45, 0x01], true) { try await $0.getMonitorIC9700() },
        set("manual notch on", [0x16, 0x48, 0x01]) { try await $0.setManualNotchIC9700(true) },
        get("manual notch", [0x16, 0x48], [0x16, 0x48, 0x00], false) { try await $0.getManualNotchIC9700() },
        set("dial lock on", [0x16, 0x50, 0x01]) { try await $0.setDialLockIC9700(true) },
        get("dial lock", [0x16, 0x50], [0x16, 0x50, 0x01], true) { try await $0.getDialLockIC9700() },
        set("digital squelch", [0x16, 0x5B, 0x01]) { try await $0.setDigitalSquelchIC9700(1) },
        get("digital squelch", [0x16, 0x5B], [0x16, 0x5B, 0x02], UInt8(2)) { try await $0.getDigitalSquelchIC9700() },
        set("NR level", [0x14, 0x06, 0x01, 0x28]) { try await $0.setNRLevelIC9700(128) },
        // The IC-9700 reports NR 8 above the level set (hardware-observed,
        // IcomCIVProtocol+IC9700LevelControls): 136 reads back as 128.
        get("NR level", [0x14, 0x06], [0x14, 0x06, 0x01, 0x36], UInt8(128)) { try await $0.getNRLevelIC9700() },
        set("notch position", [0x14, 0x0D, 0x01, 0x28]) { try await $0.setNotchPositionIC9700(128) },
        get("notch position", [0x14, 0x0D], [0x14, 0x0D, 0x00, 0x64], UInt8(64)) { try await $0.getNotchPositionIC9700() },
        set("monitor gain", [0x14, 0x15, 0x01, 0x00]) { try await $0.setMonitorGainIC9700(100) },
        get("monitor gain", [0x14, 0x15], [0x14, 0x15, 0x01, 0x00], UInt8(100)) { try await $0.getMonitorGainIC9700() },
        set("VOX gain", [0x14, 0x16, 0x01, 0x28]) { try await $0.setVoxGainIC9700(128) },
        get("VOX gain", [0x14, 0x16], [0x14, 0x16, 0x01, 0x28], UInt8(128)) { try await $0.getVoxGainIC9700() },
        set("anti-VOX gain", [0x14, 0x17, 0x00, 0x50]) { try await $0.setAntiVoxGainIC9700(50) },
        get("anti-VOX gain", [0x14, 0x17], [0x14, 0x17, 0x00, 0x50], UInt8(50)) { try await $0.getAntiVoxGainIC9700() },
    ]

    @Test(arguments: ic9700)
    func ic9700Wire(_ row: Row) async throws { try await run(.Icom.ic9700(), row) }

    // MARK: - IC-7600

    static let ic7600: [Row] = [
        set("scan stop", [0x0E, 0x00]) { try await $0.stopScanIC7600() },
        set("attenuator", [0x11, 0x12]) { try await $0.setAttenuatorIC7600(0x12) },
        get("attenuator", [0x11], [0x11, 0x06], UInt8(0x06)) { try await $0.getAttenuatorIC7600() },
        set("antenna", [0x12, 0x01]) { try await $0.setAntennaIC7600(1) },
        set("announce", [0x13, 0x01]) { try await $0.announceIC7600(1) },
        set("filter width", [0x1A, 0x03, 0x20]) { try await $0.setFilterWidthIC7600(0x20) },
        get("filter width", [0x1A, 0x03], [0x1A, 0x03, 0x31], UInt8(0x31)) { try await $0.getFilterWidthIC7600() },
        set("AGC time constant", [0x1A, 0x04, 0x05]) { try await $0.setAGCTimeConstantIC7600(5) },
        set("exchange bands", [0x07, 0xB0]) { try await $0.exchangeBandsIC7600() },
        set("equalize bands", [0x07, 0xB1]) { try await $0.equalizeBandsIC7600() },
        set("dualwatch on", [0x07, 0xC1]) { try await $0.setDualwatchIC7600(true) },
        set("dualwatch off", [0x07, 0xC0]) { try await $0.setDualwatchIC7600(false) },
        set("data mode", [0x1A, 0x06, 0x01, 0x02]) { try await $0.setDataModeIC7600(dataMode: 1, filter: 2) },
        set("preamp", [0x16, 0x02, 0x02]) { try await $0.setPreampIC7600(2) },
        get("preamp", [0x16, 0x02], [0x16, 0x02, 0x01], UInt8(1)) { try await $0.getPreampIC7600() },
        set("AGC", [0x16, 0x12, 0x03]) { try await $0.setAGCIC7600(3) },
        set("APF on", [0x16, 0x32, 0x01]) { try await $0.setAudioPeakFilterIC7600(true) },
        get("APF", [0x16, 0x32], [0x16, 0x32, 0x01], true) { try await $0.getAudioPeakFilterIC7600() },
        set("monitor on", [0x16, 0x45, 0x01]) { try await $0.setMonitorIC7600(true) },
        set("break-in on", [0x16, 0x47, 0x01]) { try await $0.setBreakInIC7600(true) },
        set("manual notch off", [0x16, 0x48, 0x00]) { try await $0.setManualNotchIC7600(false) },
        set("twin peak on", [0x16, 0x4F, 0x01]) { try await $0.setTwinPeakFilterIC7600(true) },
        set("dial lock on", [0x16, 0x50, 0x01]) { try await $0.setDialLockIC7600(true) },
        get("dial lock", [0x16, 0x50], [0x16, 0x50, 0x00], false) { try await $0.getDialLockIC7600() },
        set("inner PBT", [0x14, 0x07, 0x01, 0x28]) { try await $0.setInnerPBTIC7600(128) },
        get("inner PBT", [0x14, 0x07], [0x14, 0x07, 0x02, 0x00], 200) { try await $0.getInnerPBTIC7600() },
        set("outer PBT", [0x14, 0x08, 0x00, 0x00]) { try await $0.setOuterPBTIC7600(0) },
        set("notch position", [0x14, 0x0D, 0x01, 0x28]) { try await $0.setNotchPositionIC7600(128) },
        set("comp level", [0x14, 0x0E, 0x00, 0x50]) { try await $0.setCompLevelIC7600(50) },
        set("break-in delay", [0x14, 0x0F, 0x01, 0x00]) { try await $0.setBreakInDelayIC7600(100) },
        set("balance", [0x14, 0x10, 0x01, 0x28]) { try await $0.setBalanceIC7600(128) },
        set("drive gain", [0x14, 0x14, 0x02, 0x55]) { try await $0.setDriveGainIC7600(255) },
        set("drive gain clamps", [0x14, 0x14, 0x02, 0x55]) { try await $0.setDriveGainIC7600(300) },
        set("bright level", [0x14, 0x19, 0x00, 0x64]) { try await $0.setBrightLevelIC7600(64) },
        get("bright level", [0x14, 0x19], [0x14, 0x19, 0x00, 0x64], 64) { try await $0.getBrightLevelIC7600() },
        get("squelch", [0x15, 0x01], [0x15, 0x01, 0x01], true) { try await $0.getSquelchConditionIC7600() },
    ]

    @Test(arguments: ic7600)
    func ic7600Wire(_ row: Row) async throws { try await run(.Icom.ic7600(), row) }

    // MARK: - IC-7100

    static let ic7100: [Row] = [
        set("scan delta-F", [0x0E, 0x03]) { try await $0.startDeltaFScanIC7100() },
        set("scan fine programmed", [0x0E, 0x12]) { try await $0.startFineProgrammedScanIC7100() },
        set("scan select memory", [0x0E, 0x23]) { try await $0.startSelectMemoryScanIC7100() },
        set("scan mode select", [0x0E, 0x24]) { try await $0.startModeSelectScanIC7100() },
        set("non-select memory", [0x0E, 0xB0]) { try await $0.setNonSelectMemoryIC7100() },
        set("select memory", [0x0E, 0xB1]) { try await $0.setSelectMemoryIC7100() },
        set("scan resume off", [0x0E, 0xD0]) { try await $0.setScanResumeOffIC7100() },
        set("scan resume on", [0x0E, 0xD3]) { try await $0.setScanResumeOnIC7100() },
        set("RIT on", [0x21, 0x01, 0x01]) { try await $0.setRITIC7100(true) },
        get("RIT", [0x21, 0x01], [0x21, 0x01, 0x00], false) { try await $0.getRITIC7100() },
        set("inner PBT", [0x14, 0x07, 0x01, 0x28]) { try await $0.setInnerPBTIC7100(128) },
        set("outer PBT", [0x14, 0x08, 0x01, 0x28]) { try await $0.setOuterPBTIC7100(128) },
        set("notch position", [0x14, 0x0D, 0x00, 0x64]) { try await $0.setNotchPositionIC7100(64) },
        set("comp level", [0x14, 0x0E, 0x00, 0x50]) { try await $0.setCompLevelIC7100(50) },
        set("break-in delay", [0x14, 0x0F, 0x01, 0x00]) { try await $0.setBreakInDelayIC7100(100) },
        set("NB level", [0x14, 0x12, 0x01, 0x28]) { try await $0.setNBLevelIC7100(128) },
        get("NB level", [0x14, 0x12], [0x14, 0x12, 0x01, 0x28], UInt8(128)) { try await $0.getNBLevelIC7100() },
        set("monitor gain", [0x14, 0x15, 0x01, 0x00]) { try await $0.setMonitorGainIC7100(100) },
        set("VOX gain", [0x14, 0x16, 0x01, 0x28]) { try await $0.setVoxGainIC7100(128) },
        set("anti-VOX gain", [0x14, 0x17, 0x00, 0x50]) { try await $0.setAntiVoxGainIC7100(50) },
        set("LCD contrast", [0x14, 0x18, 0x01, 0x28]) { try await $0.setLCDContrastIC7100(128) },
        set("LCD backlight", [0x14, 0x19, 0x02, 0x55]) { try await $0.setLCDBacklightIC7100(255) },
        set("AGC", [0x16, 0x12, 0x01]) { try await $0.setAGCIC7100(1) },
        get("AGC", [0x16, 0x12], [0x16, 0x12, 0x02], UInt8(2)) { try await $0.getAGCIC7100() },
        set("monitor on", [0x16, 0x45, 0x01]) { try await $0.setMonitorIC7100(true) },
        set("break-in full", [0x16, 0x47, 0x02]) { try await $0.setBreakInIC7100(2) },
        get("break-in", [0x16, 0x47], [0x16, 0x47, 0x01], UInt8(1)) { try await $0.getBreakInIC7100() },
        set("manual notch on", [0x16, 0x48, 0x01]) { try await $0.setManualNotchIC7100(true) },
        set("DTCS on", [0x16, 0x4B, 0x01]) { try await $0.setDTCSIC7100(true) },
        set("VSC on", [0x16, 0x4C, 0x01]) { try await $0.setVSCIC7100(true) },
        set("twin peak on", [0x16, 0x4F, 0x01]) { try await $0.setTwinPeakFilterIC7100(true) },
        set("dial lock on", [0x16, 0x50, 0x01]) { try await $0.setDialLockIC7100(true) },
        set("DSP filter type", [0x16, 0x56, 0x01]) { try await $0.setDSPFilterTypeIC7100(1) },
        set("notch width", [0x16, 0x57, 0x02]) { try await $0.setManualNotchWidthIC7100(2) },
        set("SSB TX bandwidth", [0x16, 0x58, 0x01]) { try await $0.setSSBTransmitBandwidthIC7100(1) },
        set("digital squelch", [0x16, 0x5B, 0x01]) { try await $0.setDigitalSquelchIC7100(1) },
        get("squelch status", [0x15, 0x01], [0x15, 0x01, 0x01], true) { try await $0.getSquelchStatusIC7100() },
        get("various SQL", [0x15, 0x05], [0x15, 0x05, 0x00], false) { try await $0.getVariousSQLStatusIC7100() },
        // Big-endian BCD; both used to trap on UInt8 overflow.
        get("PO meter", [0x15, 0x11], [0x15, 0x11, 0x01, 0x28], UInt8(128)) { try await $0.getPOMeterLevelIC7100() },
        get("PO meter 100%", [0x15, 0x11], [0x15, 0x11, 0x02, 0x13], UInt8(213)) { try await $0.getPOMeterLevelIC7100() },
        set("attenuator", [0x11, 0x20]) { try await $0.setAttenuatorIC7100(0x20) },
        set("preamp", [0x16, 0x02, 0x01]) { try await $0.setPreampIC7100(1) },
        set("announce all", [0x13, 0x00]) { try await $0.announceFrequencyModeAndSignalIC7100() },
    ]

    @Test(arguments: ic7100)
    func ic7100Wire(_ row: Row) async throws { try await run(.Icom.ic7100(), row) }

    /// Every model-specific method refuses the wrong radio without I/O.
    @Test func otherModelsAreRefusedWithoutIO() async throws {
        let rig = try RigController(radio: .Icom.ic7300(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        for row in Self.ic9700 + Self.ic7600 + Self.ic7100 {
            await #expect(throws: RigError.self, "\(row.name)") { _ = try await row.call(proto) }
        }
        #expect(await mock.recordedWrites.isEmpty)
    }
}
