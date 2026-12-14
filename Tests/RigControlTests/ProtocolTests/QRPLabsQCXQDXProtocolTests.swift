import Foundation
import Testing
@testable import RigControl

/// Wire tests for the QRP Labs QCX/QDX definition (Hamlib model 2052,
/// `qrplabs_caps`, `ts480.c:1482-1681` @c615128f2): a TS-480 command subset
/// on ``KenwoodProtocol`` with the QRP Labs special cases from `kenwood.c`.
@Suite struct QRPLabsQCXQDXProtocolTests {
    private static func ascii(_ value: String) -> Data { value.data(using: .ascii)! }

    /// The QDX's malformed `IF` reply quoted in Hamlib `ic10.c:558-563`:
    /// 36 characters before `;` (P14 is one digit, not two). TX/RX is at
    /// offset 28, mode 29, RX VFO 30, split 32.
    private static let qdxIF = "IF00014074000     +00000000003000000"

    /// ``qdxIF`` with the TX/RX flag (offset 28) and split flag (32) set.
    private static func qdxIF(transmitting: Bool = false, split: Bool = false) -> String {
        var chars = Array(qdxIF)
        chars[28] = transmitting ? "1" : "0"
        chars[32] = split ? "1" : "0"
        return String(chars)
    }

    private func make() async throws -> (MockTransport, KenwoodProtocol) {
        let mock = MockTransport()
        let proto = try #require(
            RadioDefinition.QRPLabs.qcxQDX.createProtocol(transport: mock) as? KenwoodProtocol
        )
        try await proto.connect()
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID020;"))
        return (mock, proto)
    }

    private func sent(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites.map { String(data: $0, encoding: .ascii) ?? "" }
    }

    // MARK: - Definition

    @Test func catalogMetadata() async throws {
        let radio = RadioDefinition.QRPLabs.qcxQDX
        #expect(radio.manufacturer == .qrpLabs)
        #expect(radio.model == "QCX/QDX")
        #expect(radio.fullName == "QRP Labs QCX/QDX")
        // rigctl opens at serial_rate_max (rig.c:794); ts480.c:1494-1499.
        #expect(radio.defaultBaudRate == 115_200)
        #expect(radio.serialDefaults.stopBits == 1)
        #expect(radio.serialDefaults.parity == .none)
        #expect(!radio.serialDefaults.hardwareFlowControl)
        #expect(!radio.serialDefaults.softwareFlowControl)
        #expect(radio.preferredDataMode == .usb)
        #expect(radio.verificationStatus == .definition)
        #expect(RadioDefinition.QRPLabs.allRadios.contains { $0.model == "QCX/QDX" })
    }

    @Test func factoryBuildsTS480KenwoodProtocolWithQRPLabsProfiles() async throws {
        let proto = try #require(
            RadioDefinition.QRPLabs.qcxQDX.createProtocol(transport: MockTransport()) as? KenwoodProtocol
        )
        #expect(await proto.levelProfile.usesQRPLabsModeTable)
        #expect(await proto.levelProfile == .qrpLabsQCXQDX)
        #expect(await proto.dcdProfile == .single)
        #expect(await proto.splitProfile == .frFT)
    }

    @Test func capabilitiesMatchHamlibCaps() {
        let caps = RadioCapabilitiesDatabase.QRPLabs.qcxQDX
        #expect(caps.frequencyRange == FrequencyRange(min: 100_000, max: 59_999_999))
        #expect(caps.supportedModes == [.lsb, .usb, .cw, .cwR, .am, .fm, .rtty, .rttyR, .dataLSB, .dataUSB])
        #expect(caps.hasVFOB && caps.hasSplit && caps.powerControl)
        #expect(caps.supportsRIT && caps.supportsXIT && caps.supportsSignalStrength)
        #expect(caps.supportsRFPowerMeter && caps.supportsSWRMeter)
        #expect(caps.supportsALCMeter && caps.supportsCompMeter)
        #expect(caps.supportsCWKeyer && caps.supportsSendCW)
        #expect(caps.preampLevels == [12])
        #expect(caps.supportedVFOOperations == .kenwoodStandard)
        // Not in qrplabs_caps: antenna, scan, CTCSS / DCS, dual receiver.
        #expect(caps.antennaCount == 1)
        #expect(!caps.supportsVFOScan && !caps.supportsMemoryScan)
        #expect(!caps.supportsCTCSS && !caps.supportsDCS && !caps.hasDualReceiver)
        #expect(!caps.supportedFunctions.contains(.ctcssTone))
        #expect(!caps.supportedFunctions.contains(.autoNotch))
        // Region 2 transmit bands, including 60 m (ts480.c:1545-1568).
        #expect(caps.detailedFrequencyRanges.filter(\.canTransmit).count == 11)
        #expect(caps.detailedFrequencyRanges.first?.min == 100_000)
        #expect(caps.detailedFrequencyRanges.last?.max == 59_999_999)
        #expect(caps.detailedFrequencyRanges.contains { $0.canTransmit && $0.contains(5_330_500) })
        #expect(!caps.detailedFrequencyRanges.contains { $0.canTransmit && $0.contains(4_500_000) })
    }

    // MARK: - Frequency

    @Test func setFrequencyUsesFAAndIsVerified() async throws {
        let (mock, proto) = try await make()
        try await proto.setFrequency(14_074_000, vfo: .a)
        try await proto.setFrequency(7_074_000, vfo: .b)
        #expect(await sent(mock) == ["FA00014074000;", "ID;", "FB00007074000;", "ID;"])
    }

    @Test func getFrequencyReadsFA() async throws {
        let (mock, proto) = try await make()
        await mock.setResponse(for: Self.ascii("FA;"), response: Self.ascii("FA00010136000;"))
        #expect(try await proto.getFrequency(vfo: .a) == 10_136_000)
    }

    // MARK: - Mode (Hamlib emulation remap, kenwood.c:3108-3118 / 3523-3533)

    @Test(arguments: [
        (Mode.usb, "MD2;"), (.lsb, "MD1;"), (.cw, "MD3;"), (.cwR, "MD7;"),
        (.fm, "MD4;"), (.am, "MD5;"),
        (.dataUSB, "MD9;"), (.dataLSB, "MD6;"), (.rtty, "MD6;"), (.rttyR, "MD9;"),
    ])
    func setModeMatchesHamlib(mode: Mode, wire: String) async throws {
        let (mock, proto) = try await make()
        try await proto.setMode(mode, vfo: .a)
        #expect(await sent(mock) == [wire, "ID;"])
    }

    @Test(arguments: [
        ("MD2;", Mode.usb), ("MD1;", .lsb), ("MD3;", .cw), ("MD7;", .cwR),
        ("MD4;", .fm), ("MD5;", .am), ("MD6;", .dataLSB), ("MD9;", .dataUSB),
    ])
    func getModeMatchesHamlib(reply: String, mode: Mode) async throws {
        let (mock, proto) = try await make()
        await mock.setResponse(for: Self.ascii("MD;"), response: Self.ascii(reply))
        #expect(try await proto.getMode(vfo: .a) == mode)
    }

    @Test func tuneModeCodeIsRejected() async throws {
        // Code 8 is TUNE in kenwood_mode_table; there is no Mode for it.
        let (mock, proto) = try await make()
        await mock.setResponse(for: Self.ascii("MD;"), response: Self.ascii("MD8;"))
        await #expect(throws: RigError.self) { try await proto.getMode(vfo: .a) }
    }

    // MARK: - PTT and the 36-character IF reply

    @Test func pttUsesTXAndRX() async throws {
        let (mock, proto) = try await make()
        try await proto.setPTT(true)
        try await proto.setPTT(false)
        #expect(await sent(mock) == ["TX;", "RX;"])
    }

    @Test(arguments: [false, true])
    func getPTTReadsOffset28OfShortIFReply(transmitting: Bool) async throws {
        let (mock, proto) = try await make()
        let reply = Self.qdxIF(transmitting: transmitting)
        #expect(reply.count == 36)
        await mock.setResponse(for: Self.ascii("IF;"), response: Self.ascii(reply + ";"))
        #expect(try await proto.getPTT() == transmitting)
        #expect(await sent(mock) == ["IF;"])
    }

    @Test(arguments: [false, true])
    func splitReadsOffset32OfShortIFReply(split: Bool) async throws {
        let (mock, proto) = try await make()
        await mock.setResponse(for: Self.ascii("IF;"), response: Self.ascii(Self.qdxIF(split: split) + ";"))
        #expect(try await proto.getSplit() == split)
        let routing = try await proto.getSplitRouting()
        #expect(routing.enabled == split)
        #expect(routing.txVFO == (split ? .b : .a))
    }

    @Test func setSplitSendsFRThenFT() async throws {
        // kenwood_set_split_vfo: FR before FT (the .frFT profile).
        let (mock, proto) = try await make()
        try await proto.setSplit(true)
        #expect(await sent(mock) == ["FR0;", "ID;", "FT1;", "ID;"])
    }

    @Test func rfPowerMeterAcceptsShortIFReply() async throws {
        // Receiving: IF offset 28 is 0, so the meter reads zero without SM0.
        let (mock, proto) = try await make()
        await mock.setResponse(for: Self.ascii("IF;"), response: Self.ascii(Self.qdxIF + ";"))
        let reading = try await proto.getRFPowerOut()
        #expect(reading.raw == 0)
        #expect(await sent(mock) == ["IF;"])
    }

    @Test func rfPowerMeterReadsSM0WhileTransmitting() async throws {
        let (mock, proto) = try await make()
        await mock.setResponse(for: Self.ascii("IF;"), response: Self.ascii(Self.qdxIF(transmitting: true) + ";"))
        await mock.setResponse(for: Self.ascii("SM0;"), response: Self.ascii("SM00010;"))
        let reading = try await proto.getRFPowerOut()
        #expect(reading.raw == 10)
        #expect(reading.normalized == 0.5)   // TS-480 scale 0...20 (ts480.c:735)
    }

    @Test func otherTS480ProfilesStillRequire37CharacterIF() async throws {
        // Hamlib relaxes the IF length for RIG_MODEL_QRPLABS only
        // (kenwood.c:1330-1331); a real TS-480 must keep the strict check.
        let mock = MockTransport()
        let proto = try #require(
            RadioDefinition.Kenwood.ts480SAT.createProtocol(transport: mock) as? KenwoodProtocol
        )
        try await proto.connect()
        await mock.reset()
        await mock.setResponse(for: Self.ascii("IF;"), response: Self.ascii(Self.qdxIF + ";"))
        await #expect(throws: RigError.self) { try await proto.getRFPowerOut() }
    }

    // MARK: - Other quirks

    @Test(arguments: [("BY0;", false), ("BY1;", true)])
    func dcdIsOneDigit(reply: String, busy: Bool) async throws {
        // kenwood_get_dcd expects 3 characters for this model (kenwood.c:5878-5886).
        let (mock, proto) = try await make()
        await mock.setResponse(for: Self.ascii("BY;"), response: Self.ascii(reply))
        #expect(try await proto.getDCD(vfo: .a) == busy)
    }

    @Test func dcdRejectsTwoDigitReply() async throws {
        let (mock, proto) = try await make()
        await mock.setResponse(for: Self.ascii("BY;"), response: Self.ascii("BY10;"))
        await #expect(throws: RigError.self) { try await proto.getDCD(vfo: .a) }
    }

    @Test func cwTextIsUnpadded() async throws {
        // kenwood_send_morse: "KY %s" for RIG_MODEL_QRPLABS (kenwood.c:6287-6289);
        // rigctl -m 2052 at c615128f2 sends `KY;` then `KY CQ;`. Hamlib skips
        // the `ID;` check after `KY ` (kenwood.c:428); KenwoodProtocol sends
        // it for every Kenwood-protocol radio, which this test pins as-is.
        let (mock, proto) = try await make()
        await mock.setResponse(for: Self.ascii("KY;"), response: Self.ascii("KY0;"))
        try await proto.sendCW("cq de va3ztf")
        #expect(await sent(mock) == ["KY;", "KY CQ DE VA3ZTF;", "ID;"])
    }

    @Test func powerStateIsUnsupportedWithoutIO() async throws {
        // qrplabs_caps has no set_powerstat / get_powerstat; has_ps = 0.
        let (mock, proto) = try await make()
        await #expect(throws: RigError.unsupportedOperation("Remote power control not supported by this radio")) {
            try await proto.setPowerState(true)
        }
        await #expect(throws: RigError.unsupportedOperation("Remote power control not supported by this radio")) {
            _ = try await proto.getPowerState()
        }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func antennaSelectionIsUnsupported() async throws {
        let (mock, proto) = try await make()
        await #expect(throws: RigError.self) { try await proto.selectAntenna(2) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func clockIsNotOfferedThroughRigController() async throws {
        // Hamlib has TM; SwiftRigControl does not implement it for this
        // model yet, so the controller reports no clock instead of guessing.
        let rig = try RigController(radio: .QRPLabs.qcxQDX, connection: .mock)
        try await rig.connect()
        #expect(await rig.supportsRadioClock == false)
        await #expect(throws: RigError.self) { _ = try await rig.radioClock() }
    }
}
