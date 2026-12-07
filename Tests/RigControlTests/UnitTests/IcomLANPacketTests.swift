import Testing
@testable import RigControl

/// Byte-exact checks of the Icom LAN packet codec.
///
/// Every expected hex string was produced by compiling Hamlib's
/// `rigs/icom/network_proto.c` (upstream `bdd8272`) and calling its builders
/// with the same arguments; parse expectations come from feeding its parsers
/// the same bytes. Nothing here has been run against a radio.
@Suite struct IcomLANPacketTests {
    private func bytes(_ hex: String) -> [UInt8] {
        var out: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            out.append(UInt8(hex[index..<next], radix: 16)!)
            index = next
        }
        return out
    }

    private let local: UInt32 = 0x1234_5678
    private let remote: UInt32 = 0xA1A2_A3A4

    // MARK: Passcode

    @Test func passcodeMatchesHamlib() {
        let cases: [(String, String)] = [
            ("", "00000000000000000000000000000000"),
            ("a", "38000000000000000000000000000000"),
            ("user", "5c22555c000000000000000000000000"),
            ("Password123", "5b2b5c447a2236774972780000000000"),
            ("~~~~~~~~~~~~~~~~", "52475d4c42662023464e57453d677660"),
            ("Zz!@#$%^&*()_+-=", "307a423e46573d40602d5968777d7243"),
            ("0123456789abcdef", "6259687c7d2973215a4a77266a53695c"),
            (" ", "47000000000000000000000000000000"),
        ]
        for (text, hex) in cases {
            #expect(IcomLANPacket.passcode(text) == bytes(hex), "passcode of \(text)")
        }
    }

    @Test func passcodeTruncatesAtSixteenBytes() {
        let long = String(repeating: "a", count: 40)
        #expect(IcomLANPacket.passcode(long).count == 16)
        #expect(IcomLANPacket.passcode(long) == IcomLANPacket.passcode(String(long.prefix(16))))
    }

    // MARK: Control, ping, open/close, retransmit

    @Test func controlPacketsMatchHamlib() {
        #expect(IcomLANPacket.control(.probe, sequence: 0, localID: local, remoteID: 0)
            == bytes("10000000030000001234567800000000"))
        #expect(IcomLANPacket.control(.ready, sequence: 1, localID: local, remoteID: remote)
            == bytes("100000000600010012345678a1a2a3a4"))
        #expect(IcomLANPacket.control(.idle, sequence: 0x1234, localID: local, remoteID: remote)
            == bytes("100000000000341212345678a1a2a3a4"))
    }

    @Test func pingMatchesHamlibAndRoundTrips() throws {
        let ping = IcomLANPacket.ping(
            reply: 0, timeMilliseconds: 0x0102_0304, sequence: 0x42, localID: local, remoteID: remote)
        #expect(ping == bytes("150000000700420012345678a1a2a3a40004030201"))
        let parsed = try IcomLANPacket.parsePing(ping)
        #expect(parsed.reply == 0)
        #expect(parsed.timeMilliseconds == 0x0102_0304)
        #expect(IcomLANPacket.ping(reply: 1, timeMilliseconds: 0xdead_beef, sequence: 0xffff, localID: 1, remoteID: 2)
            == bytes("150000000700ffff000000010000000201efbeadde"))
    }

    @Test func openAndCloseMatchHamlib() {
        #expect(IcomLANPacket.openClose(magic: 0x04, sendSequence: 1, sequence: 2, localID: local, remoteID: remote)
            == bytes("160000000000020012345678a1a2a3a401c000000104"))
        #expect(IcomLANPacket.openClose(magic: 0x00, sendSequence: 0xfffe, sequence: 3, localID: local, remoteID: remote)
            == bytes("160000000000030012345678a1a2a3a401c000fffe00"))
    }

    @Test func retransmitRequestsMatchHamlib() throws {
        // One sequence rides in the header; several are repeated le16 pairs.
        #expect(try IcomLANPacket.retransmitRequest(sequences: [0x0102], localID: local, remoteID: remote)
            == bytes("100000000100020112345678a1a2a3a4"))
        #expect(try IcomLANPacket.retransmitRequest(sequences: [0x0102, 0xfffe, 0], localID: local, remoteID: remote)
            == bytes("1c0000000100000012345678a1a2a3a402010201fefffeff00000000"))
        #expect(throws: IcomLAN.PacketError.invalidPayload) {
            try IcomLANPacket.retransmitRequest(sequences: [], localID: local, remoteID: remote)
        }
    }

    // MARK: CI-V and audio data

    @Test func civPacketMatchesHamlibAndRoundTrips() throws {
        let frame: [UInt8] = [0xfe, 0xfe, 0xa2, 0xe0, 0x03, 0xfd]
        let packet = try IcomLANPacket.civ(
            frame: frame, reply: 0xc1, sendSequence: 7, sequence: 9, localID: local, remoteID: remote)
        #expect(packet == bytes("1b0000000000090012345678a1a2a3a4c106000007fefea2e003fd"))
        let parsed = try IcomLANPacket.parseCIV(packet)
        #expect(parsed.frame == frame)
        #expect(parsed.reply == 0xc1)
        #expect(parsed.sendSequence == 7)
    }

    @Test func civRejectsEmptyAndOversizedFrames() {
        #expect(throws: IcomLAN.PacketError.invalidPayload) {
            try IcomLANPacket.civ(frame: [], sendSequence: 0, sequence: 0, localID: 0, remoteID: 0)
        }
        #expect(throws: IcomLAN.PacketError.invalidPayload) {
            try IcomLANPacket.civ(
                frame: [UInt8](repeating: 1, count: 70_000), sendSequence: 0, sequence: 0, localID: 0, remoteID: 0)
        }
    }

    @Test func civParseRejectsAPayloadLongerThanThePacket() {
        var packet = bytes("1b0000000000090012345678a1a2a3a4c106000007fefea2e003fd")
        packet.removeLast(2)
        #expect(throws: IcomLAN.PacketError.malformed) { try IcomLANPacket.parseCIV(packet) }
        #expect(throws: IcomLAN.PacketError.truncated) { try IcomLANPacket.parseCIV([UInt8](repeating: 0, count: 0x14)) }
    }

    @Test func audioPacketMatchesHamlibAndRoundTrips() throws {
        let packet = try IcomLANPacket.audio(
            payload: [1, 2, 3, 4], identifier: 0x8010, sendSequence: 3, sequence: 4, localID: local, remoteID: remote)
        #expect(packet == bytes("1c0000000000040012345678a1a2a3a4108000030000000401020304"))
        let parsed = try IcomLANPacket.parseAudio(packet)
        #expect(parsed == IcomLANPacket.Audio(identifier: 0x8010, sendSequence: 3, payload: [1, 2, 3, 4]))
    }

    // MARK: Authentication requests

    @Test func loginMatchesHamlib() {
        let login = IcomLANPacket.login(
            username: "user", password: "Password123", clientName: "SwiftRigControl", innerSequence: 0x30,
            tokenRequest: 0x1234, token: 0, sequence: 5, localID: local, remoteID: remote)
        #expect(login == bytes(
            "800000000000050012345678a1a2a3a40000007001000030000012340000000000000000000000000000000000000000"
            + "000000000000000000000000000000005c22555c0000000000000000000000005b2b5c447a2236774972780000000000"
            + "5377696674526967436f6e74726f6c0000000000000000000000000000000000"))
        #expect(IcomLANPacket.login(
            username: "u", password: "p", clientName: "c", innerSequence: 0x31, tokenRequest: 0x1234,
            token: 0xCAFE_BABE, sequence: 6, localID: 1, remoteID: 2)
            == bytes(
                "80000000000006000000000100000002000000700100003100001234cafebabe00000000000000000000000000000000"
                + "000000000000000000000000000000005c000000000000000000000000000000280000000000000000000000000000"
                + "006300000000000000000000000000000000000000000000000000000000000000"))
    }

    @Test func tokenRequestsMatchHamlib() {
        #expect(IcomLANPacket.token(
            request: .create, innerSequence: 0x31, tokenRequest: 0x1234, token: 0xCAFE_BABE, authID: nil,
            sequence: 6, localID: local, remoteID: remote)
            == bytes("400000000000060012345678a1a2a3a4000000300102003100001234cafebabe"
                + "0000000000000000000000000000000000000000000000000000000000000000"))
        let authID = (0..<16).map { UInt8(0xA0 + $0) }
        #expect(IcomLANPacket.token(
            request: .renew, innerSequence: 0x40, tokenRequest: 0x1234, token: 0xCAFE_BABE, authID: authID,
            sequence: 0x10, localID: local, remoteID: remote)
            == bytes("400000000000100012345678a1a2a3a4000000300105004000001234cafebabe"
                + "a0a1a2a3a4a5a6a7a8a9aaabacadaeaf00000000000000000000000000000000"))
        #expect(IcomLANPacket.token(
            request: .remove, innerSequence: 0x41, tokenRequest: 0x1234, token: 0xCAFE_BABE, authID: nil,
            sequence: 0x11, localID: local, remoteID: remote)
            == bytes("400000000000110012345678a1a2a3a4000000300101004100001234cafebabe"
                + "0000000000000000000000000000000000000000000000000000000000000000"))
    }

    @Test func connectionInfoMatchesHamlib() {
        let request = IcomLAN.ConnectionInfoRequest(
            innerSequence: 0x32, tokenRequest: 0x1234, token: 0xCAFE_BABE,
            identity: (0..<16).map { UInt8(0xA0 + $0) }, radioName: "IC-9700", username: "user",
            rxEnable: true, txEnable: true, rxCodec: 0x04, txCodec: 0x04, rxRate: 48000, txRate: 48000,
            civPort: 54321, audioPort: 54322, txBufferMilliseconds: 150, convertAudio: true)
        #expect(IcomLANPacket.connectionInfo(request, sequence: 7, localID: local, remoteID: remote)
            == bytes(
                "900000000000070012345678a1a2a3a4000000800103003200001234cafebabea0a1a2a3a4a5a6a7a8a9aaabacadaeaf"
                + "0000000000000000000000000000000049432d39373030000000000000000000000000000000000000000000000000"
                + "005c22555c000000000000000000000000010104040000bb800000bb800000d4310000d43200000096010000000000"
                + "0000"))
    }

    // MARK: Responses

    @Test func loginResponseParsesAcceptedAndRejected() throws {
        let accepted = bytes(
            "60000000000000000000000000000000000000000000000000001234cafebabe00310000000000000000000000000000" +
            "000000000000000000000000000000004654544800000000000000000000000000000000000000000000000000000000")
        let ok = try IcomLANPacket.parseLoginResponse(accepted)
        #expect(ok.tokenRequest == 0x1234)
        #expect(ok.token == 0xCAFE_BABE)
        #expect(ok.authStartID == 0x31)
        #expect(ok.error == 0)
        #expect(ok.connection == "FTTH")

        let rejected = bytes(
            "600000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000" +
            "fffffffe0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000")
        #expect(try IcomLANPacket.parseLoginResponse(rejected).error == IcomLAN.loginErrorCredentials)
        #expect(throws: IcomLAN.PacketError.truncated) { try IcomLANPacket.parseLoginResponse([UInt8](repeating: 0, count: 0x5f)) }
    }

    @Test func statusParsesPortsAndFailure() throws {
        let good = bytes(
            "500000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000" +
            "000000000000000000000000000000000000c3520000c3530000000000000000")
        #expect(try IcomLANPacket.parseStatus(good)
            == IcomLAN.Status(error: 0, disconnect: false, civPort: 50002, audioPort: 50003))

        // A failed connection-info request: error 0xffffffff and the disconnect flag, no ports.
        let bad = bytes(
            "500000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000" +
            "ffffffff00000000000000000000000001000000000000000000000000000000")
        #expect(try IcomLANPacket.parseStatus(bad)
            == IcomLAN.Status(error: 0xffff_ffff, disconnect: true, civPort: 0, audioPort: 0))
        #expect(throws: IcomLAN.PacketError.truncated) { try IcomLANPacket.parseStatus([UInt8](repeating: 0, count: 0x4f)) }
    }

    @Test func capabilitiesParseTwoRadiosAndSelectByNameOrIndex() throws {
        let packet = bytes(
            "0e0100000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000" +
            "00000000000000000000000000000000000210111213141516108019c0c1c2c3c4c549432d3937303000000000000000" +
            "00000000000000000000000000000000000049434f4d5f56415544494f00000000000000000000000000000000000000" +
            "00003f07a2018b018b0000000001c2000000000000000000707172737475767778797a7b7c7d7e7f49432d3736313000" +
            "00000000000000000000000000000000000000000000000049434f4d5f56415544494f32000000000000000000000000" +
            "0000000000000000070798018b00000000000001c2000000000000000000")
        let caps = try IcomLANPacket.parseCapabilities(packet)
        #expect(caps.radioCount == 2)
        #expect(caps.radios.count == 2)

        let ic9700 = caps.radios[0]
        #expect(ic9700.name == "IC-9700")
        #expect(ic9700.audioName == "ICOM_VAUDIO")
        #expect(ic9700.usesMAC)
        #expect(ic9700.commonCap == 0x8010)
        #expect(ic9700.macAddress == [0xc0, 0xc1, 0xc2, 0xc3, 0xc4, 0xc5])
        #expect(ic9700.connectionType == 0x073f)
        #expect(ic9700.civAddress == 0xa2)
        #expect(ic9700.rxRates == 0x8b01)
        #expect(ic9700.txRates == 0x8b01)
        #expect(ic9700.baudRate == 115_200)
        #expect(ic9700.identity.count == 16)

        let ic7610 = caps.radios[1]
        #expect(ic7610.name == "IC-7610")
        #expect(!ic7610.usesMAC)
        #expect(ic7610.commonCap == 0x7877)
        #expect(ic7610.connectionType == 0x0707)
        #expect(ic7610.civAddress == 0x98)
        #expect(ic7610.txRates == 0)

        // Hamlib: index 1 -> 1, "ic-7610" -> 1, unknown name -> -RIG_ENTARGET, index 5 -> -RIG_EINVAL.
        #expect(IcomLANPacket.selectRadio(in: caps, index: 1, name: nil) == 1)
        #expect(IcomLANPacket.selectRadio(in: caps, index: nil, name: "ic-7610") == 1)
        #expect(IcomLANPacket.selectRadio(in: caps, index: nil, name: "IC-705") == nil)
        #expect(IcomLANPacket.selectRadio(in: caps, index: 5, name: nil) == nil)
        #expect(IcomLANPacket.selectRadio(in: caps, index: nil, name: "") == nil)
    }

    @Test func capabilitiesKeepWhatDecodedWhenTruncated() throws {
        var packet = [UInt8](repeating: 0, count: 0x42 + 0x66)
        packet.putBE16(3, at: 0x40)  // claims three radios, carries one
        let caps = try IcomLANPacket.parseCapabilities(packet)
        #expect(caps.radioCount == 3)
        #expect(caps.radios.count == 1)
        #expect(throws: IcomLAN.PacketError.truncated) { try IcomLANPacket.parseCapabilities([UInt8](repeating: 0, count: 0x41)) }
    }

    @Test func rateBitmapsDecode() {
        #expect(IcomLANPacket.rateSupported(0x8b01, hertz: 48000))
        #expect(IcomLANPacket.rateSupported(0x8b01, hertz: 24000))
        #expect(IcomLANPacket.rateSupported(0x8b01, hertz: 8000))
        #expect(!IcomLANPacket.rateSupported(0x8b01, hertz: 44100))
        #expect(!IcomLANPacket.rateSupported(0xffff, hertz: 50000))
        #expect(IcomLANPacket.rates(in: 0x8b01) == [48000, 24000, 16000, 12000, 8000])
        #expect(IcomLANPacket.rates(in: 0).isEmpty)
    }

    @Test func connectionIDUsesTheLastTwoOctetsAndThePort() {
        #expect(IcomLANPacket.makeID(ipv4: (192, 168, 1, 50), port: 54321) == 0x0132_d431)
    }

    // MARK: Classification

    private func sized(_ length: Int, type: UInt16 = 0, claim: Int? = nil, set: (inout [UInt8]) -> Void = { _ in }) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: max(length, 16))
        packet.putLE32(UInt32(claim ?? length), at: 0)
        packet.putLE16(type, at: 4)
        set(&packet)
        return packet
    }

    @Test func classificationFollowsTheSocketRole() {
        #expect(IcomLANPacket.classify(sized(0x10), role: .control) == .control)
        #expect(IcomLANPacket.classify(sized(0x15, type: 7), role: .civ) == .ping)
        #expect(IcomLANPacket.classify(sized(0x10, type: 1), role: .audio) == .retransmit)
        #expect(IcomLANPacket.classify(sized(0x16) { $0[0x10] = 1; $0[0x11] = 0xc0 }, role: .civ) == .openClose)
        #expect(IcomLANPacket.classify(sized(0x1b) { $0[0x10] = 0xc0; $0.putLE16(6, at: 0x11) }, role: .civ) == .civ)
        #expect(IcomLANPacket.classify(sized(0x1b) { $0[0x10] = 0x00; $0.putLE16(6, at: 0x11) }, role: .civ) == .unknown)
        #expect(IcomLANPacket.classify(sized(0x1c) { $0.putBE16(4, at: 0x16) }, role: .audio) == .audio)
    }

    @Test func managementPacketsAreRecognisedOnTheControlSocketOnly() {
        #expect(IcomLANPacket.classify(sized(0x50), role: .control) == .status)
        #expect(IcomLANPacket.classify(sized(0x50), role: .civ) == .unknown)
        #expect(IcomLANPacket.classify(sized(0x14), role: .control) == .watchdog)
        #expect(IcomLANPacket.classify(sized(0x40), role: .control) == .token)
        #expect(IcomLANPacket.classify(sized(0x60), role: .control) == .loginResponse)
        #expect(IcomLANPacket.classify(sized(0x30), role: .control) == .unknown)
        #expect(IcomLANPacket.classify(sized(0x42 + 0x66), role: .control) == .capabilities)
        #expect(IcomLANPacket.classify(sized(0x42 + 0x66 * 2), role: .control) == .capabilities)
        #expect(IcomLANPacket.classify(sized(0x42), role: .control) == .unknown)
    }

    @Test func aDatagramClaimingMoreThanItCarriesIsUnknown() {
        var packet = [UInt8](repeating: 0, count: 0x10)
        packet.putLE32(0x40, at: 0)
        #expect(IcomLANPacket.classify(packet, role: .control) == .unknown)
        #expect(IcomLANPacket.classify([1, 2, 3], role: .control) == .unknown)
    }
}
