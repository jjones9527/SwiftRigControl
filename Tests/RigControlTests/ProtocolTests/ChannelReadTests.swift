import Foundation
import Testing
@testable import RigControl

/// rigctld `h` (get_channel): Hamlib's emulation in mem.c and `dump_chan`
/// (rigctl_parse.c:5053), checked against the reference `rigctl` output.
@Suite struct ChannelReadTests {

    private func make(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = await proto.transport as! MockSerialTransport
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock, await proto.civAddress)
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }

    @Test func zeroChannelPrintsLikeTheReference() {
        // `rigctl -m 1 h 3 1` (dummy rig, nothing read): the first six lines.
        var chan = RigctldCommandHandler.ChannelSnapshot()
        chan.number = 3
        chan.vfo = "MEM"
        let lines = RigctldCommandHandler.dumpChannel(chan).data
        #expect(Array(lines.prefix(7)) == [
            "Channel: 3, Name: ''",
            "VFO: MEM, Antenna: 0, Split: OFF",
            "Freq:   0.0 Hz\tMode:   \tWidth:   0.0 Hz",
            "txFreq: 0.0 Hz\ttxMode: \ttxWidth: 0.0 Hz",
            "Shift: None, Offset: 0.0 Hz, Step: 0.0 Hz, RIT: 0.0 Hz, XIT: 0.0 Hz",
            "CTCSS: 0.0Hz, CTCSSsql: 0.0Hz, DCS: 0.0, DCSsql: 0.0",
            "Functions: ",
        ])
        #expect(lines[7] == "Levels:")
    }

    @Test func levelsListsFloatsAsPercentAndSeparatesWithCommaTab() {
        var chan = RigctldCommandHandler.ChannelSnapshot()
        chan.levelBits = [0, 3]
        chan.levels = [3: 0.5, 0: 10]
        #expect(RigctldCommandHandler.dumpChannel(chan).data[7] == "Levels: PREAMP: 10,\t AF: 50%")
    }

    @Test func frequenciesUseHamlibUnits() {
        #expect(RigctldCommandHandler.protocolFrequency(14_074_000) == "14.0740000 MHz")
        #expect(RigctldCommandHandler.protocolFrequency(7_100) == "7.1000 kHz")
        #expect(RigctldCommandHandler.protocolFrequency(2_400) == "2.4000 kHz")
        #expect(RigctldCommandHandler.protocolFrequency(144_000_000_000) == "144.0000000000 GHz")
        #expect(RigctldCommandHandler.protocolFrequency(-30) == "-30.0 Hz")
    }

    @Test func readOnlyReturnsTheRequestedChannelWithoutIO() async throws {
        let (handler, mock, _) = try await make(.Icom.ic7600())
        let response = await handler.handle(.getChannel(target: "5", readOnly: 1))
        #expect(response.returnCode == .ok)
        #expect(response.data.prefix(2) == ["Channel: 5, Name: ''", "VFO: MEM, Antenna: 0, Split: OFF"])
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func refusalsHappenBeforeAnyIO() async throws {
        let (handler, mock, _) = try await make(.Icom.ic7600())
        #expect(await handler.handle(.getChannel(target: "Bogus", readOnly: 0)).returnCode == .invalidParam)
        // IC-7400: ic746pro_get_channel answers RIG_ENIMPL for read_only = 0
        // after its read; refused before the I/O (RPRT -11 until wave 4).
        let (ic7400, mock7400, _) = try await make(.Icom.ic7400())
        #expect(await ic7400.handle(.getChannel(target: "5", readOnly: 0)).returnCode == .notImplemented)
        #expect(await mock.recordedWrites.isEmpty)
        #expect(await mock7400.recordedWrites.isEmpty)
        // K2 has no set_mem (and no chan_list), so any channel is ENAVAIL.
        let rig = try RigController(radio: .Elecraft.k2, connection: .mock)
        try await rig.connect()
        #expect(await RigctldCommandHandler(rigController: rig).handle(.getChannel(target: "5", readOnly: 0)).returnCode == .notSupported)
    }

    /// generic_save_channel reads the tones, DCS, offset and step too
    /// (mem.c:439-506); through v1.6.0 they printed 0.
    @Test func currentVFOChannelReadsTonesThroughReceiverSettings() async throws {
        let (handler, mock, address) = try await make(.Icom.ic7100())
        await mock.setResponse(for: frame(address, [0x03]),
                               response: reply(address, [0x03, 0x00, 0x00, 0x50, 0x45, 0x01]))
        await mock.setResponse(for: frame(address, [0x1B, 0x00]), response: reply(address, [0x1B, 0x00, 0x00, 0x08, 0x85]))
        await mock.setResponse(for: frame(address, [0x1B, 0x01]), response: reply(address, [0x1B, 0x01, 0x00, 0x10, 0x00]))
        let response = await handler.handle(.getChannel(target: "currVFO", readOnly: 0))
        #expect(response.returnCode == .ok)
        #expect(response.data.contains("CTCSS: 88.5Hz, CTCSSsql: 100.0Hz, DCS: 0.0, DCSsql: 0.0"))
        let writes = await mock.recordedWrites
        let toneRead = try #require(writes.firstIndex(of: frame(address, [0x1B, 0x00])))
        #expect(writes.firstIndex(of: frame(address, [0x1B, 0x01])) == toneRead + 1)
        // Untargeted: no VFO select around the reads (RIG_VFO_CURR).
        #expect(writes.allSatisfy { $0[4] != 0x07 })
    }

    @Test func parserTakesTwoArguments() throws {
        #expect(try RigctldCommandParser().parse("h 5 1") == .getChannel(target: "5", readOnly: 1))
        #expect(try RigctldCommandParser().parse("\\get_channel VFOA 0") == .getChannel(target: "VFOA", readOnly: 0))
        #expect(throws: (any Error).self) { try RigctldCommandParser().parse("h 5") }
    }

    @Test func icomMemoryReadSelectsReadsAndRestoresTheVFO() async throws {
        // IC-735 channels 1...10 declare only FREQ MODE WIDTH, so only those are read.
        let (handler, mock, address) = try await make(.Icom.ic735())
        await mock.setResponse(for: frame(address, [0x08, 0x05]), response: reply(address, [0xFB]))
        await mock.setResponse(for: frame(address, [0x03]),
                               response: reply(address, [0x03, 0x00, 0x40, 0x07, 0x14, 0x00]))
        await mock.setResponse(for: frame(address, [0x04]), response: reply(address, [0x04, 0x01, 0x01]))
        await mock.setResponse(for: frame(address, [0x07, 0x00]), response: reply(address, [0xFB]))
        let response = await handler.handle(.getChannel(target: "5", readOnly: 0))
        #expect(response.returnCode == .ok)
        #expect(response.data[0] == "Channel: 5, Name: ''")
        #expect(response.data[1] == "VFO: MEM, Antenna: 0, Split: OFF")
        #expect(response.data[2].hasPrefix("Freq:   14.0740000 MHz\tMode:   USB"))
        let writes = await mock.recordedWrites
        #expect(writes.first == frame(address, [0x08, 0x05]))
        // The VFO is selected again afterwards (mem.c:927).
        #expect(writes.last == frame(address, [0x07, 0x00]))
    }

    // MARK: - H (set_channel)

    @Test func bodyFieldsFollowTheChanListCaps() async throws {
        let (ic735, _, _) = try await make(.Icom.ic735())
        #expect(await ic735.channelBodyFields(target: "5") == [.frequency, .mode, .width])
        // A VFO name or a channel outside the list is RIG_ECONF in Hamlib.
        #expect(await ic735.channelBodyFields(target: "VFOA") == nil)
        #expect(await ic735.channelBodyFields(target: "500") == nil)
        // The IC-7600's rows declare no fields.
        let (ic7600, _, _) = try await make(.Icom.ic7600())
        #expect(await ic7600.channelBodyFields(target: "5") == [])
        // IC-7000 channel 5: FREQ MODE WIDTH SPLIT TXFREQ TXMODE TXWIDTH RPTRSHIFT RPTROFS FUNC TONE CTCSS (order is Hamlib's).
        let (ic7000, _, _) = try await make(.Icom.ic7000())
        #expect(await ic7000.channelBodyFields(target: "5") == [
            .frequency, .mode, .width, .txFrequency, .txMode, .txWidth, .split,
            .shift, .offset, .functions, .ctcssTone, .ctcssSql,
        ])
    }

    @Test func parserReadsTheTargetOnly() throws {
        #expect(try RigctldCommandParser().parse("H 5") == .setChannel(target: "5", body: []))
        #expect(throws: (any Error).self) { try RigctldCommandParser().parse("H") }
    }

    @Test func refusalsDoNoIO() async throws {
        let (ic735, mock, _) = try await make(.Icom.ic735())
        #expect(await ic735.handle(.setChannel(target: "VFOA", body: [])).returnCode == .invalidConfig)
        #expect(await ic735.handle(.setChannel(target: "5", body: ["14074000"])).returnCode == .invalidParam)
        #expect(await ic735.handle(.setChannel(target: "5", body: ["abc", "USB", "2400"])).returnCode == .invalidParam)
        // No declared fields: Hamlib would write zeros everywhere, so refuse.
        let (ic7600, mock7600, _) = try await make(.Icom.ic7600())
        #expect(await ic7600.handle(.setChannel(target: "5", body: [])).returnCode == .notSupported)
        // IC-7400 (ic746pro_set_channel): a body without the fields is RPRT -1
        // with no I/O (RPRT -11 until wave 4, when the routine was not ported).
        let (ic7400, mock7400, _) = try await make(.Icom.ic7400())
        #expect(await ic7400.handle(.setChannel(target: "5", body: [])).returnCode == .invalidParam)
        #expect(await mock.recordedWrites.isEmpty)
        #expect(await mock7600.recordedWrites.isEmpty)
        #expect(await mock7400.recordedWrites.isEmpty)
    }

    @Test func icomWriteSelectsAppliesAndReselectsTheVFO() async throws {
        let (handler, mock, address) = try await make(.Icom.ic735())
        await mock.setResponse(for: frame(address, [0x08, 0x05]), response: reply(address, [0xFB]))
        await mock.setResponse(for: frame(address, [0x07, 0x00]), response: reply(address, [0xFB]))
        let response = await handler.handle(.setChannel(target: "5", body: ["14074000", "USB", "2400"]))
        #expect(response.returnCode == .ok)
        let writes = await mock.recordedWrites
        #expect(writes.first == frame(address, [0x08, 0x05]))
        #expect(writes.contains(frame(address, [0x05, 0x00, 0x40, 0x07, 0x14, 0x00])))
        #expect(writes.last == frame(address, [0x07, 0x00]))
    }

    // MARK: - Guards (pre-v1.5.0 review I4, owner decision; Hamlib has neither)

    @Test func emulatedChannelAccessIsRefusedWhileKeyed() async throws {
        let rig = try RigController(radio: .Icom.ic735(), connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await rig.stateCache.store(true, forKey: "ptt")   // as setPTT(true) leaves it
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.getChannel(target: "5", readOnly: 0)).returnCode == .rejected)
        #expect(await handler.handle(.setChannel(target: "5", body: ["14074000", "USB", "2400"])).returnCode == .rejected)
        #expect(await mock.recordedWrites.isEmpty)
        // A read-only request touches nothing and still answers.
        #expect(await handler.handle(.getChannel(target: "5", readOnly: 1)).returnCode == .ok)

        await rig.stateCache.store(false, forKey: "ptt")
        let address: UInt8 = 0x04
        await mock.setResponse(for: frame(address, [0x08, 0x05]), response: reply(address, [0xFB]))
        await mock.setResponse(for: frame(address, [0x07, 0x00]), response: reply(address, [0xFB]))
        #expect(await handler.handle(.setChannel(target: "5", body: ["14074000", "USB", "2400"])).returnCode == .ok)
    }

    @Test func aFailedFrequencyWriteFailsTheChannelWrite() async throws {
        let (handler, mock, address) = try await make(.Icom.ic735())
        await mock.setResponse(for: frame(address, [0x08, 0x05]), response: reply(address, [0xFB]))
        await mock.setResponse(for: frame(address, [0x07, 0x00]), response: reply(address, [0xFB]))
        let setFrequency = frame(address, [0x05, 0x00, 0x40, 0x07, 0x14, 0x00])
        await mock.setResponse(for: setFrequency, response: reply(address, [0xFA]))   // NAK
        let response = await handler.handle(.setChannel(target: "5", body: ["14074000", "USB", "2400"]))
        #expect(response.returnCode != .ok)
        let writes = await mock.recordedWrites
        #expect(writes.contains(setFrequency))
        #expect(!writes.contains { $0.count > 4 && $0[4] == 0x06 })   // no mode write after it
        #expect(writes.last == frame(address, [0x07, 0x00]))         // the VFO is still put back
    }

    // MARK: - Native reads (newcat_get_channel)

    private func makeYaesu(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0670;".utf8))
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    @Test func newcatNineDigitReplyFillsTheChannel() async throws {
        // FT-991A: MT read, 9-digit frequency, USB, memory, CTCSS tone 05 (79.7 Hz), shift +.
        let (handler, mock) = try await makeYaesu(.Yaesu.ft991A)
        await mock.setResponse(for: Data("MT005;".utf8), response: Data("MT005014074000+0000002120510;".utf8))
        let response = await handler.handle(.getChannel(target: "5", readOnly: 1))
        #expect(response.returnCode == .ok)
        #expect(response.data[1] == "VFO: MEM, Antenna: 0, Split: OFF")
        #expect(response.data[2] == "Freq:   14.0740000 MHz\tMode:   USB\tWidth:   0.0 Hz")
        #expect(response.data[4].hasPrefix("Shift: +,"))
        #expect(response.data[5].hasPrefix("CTCSS: 79.7Hz, CTCSSsql: 0.0Hz"))
        #expect(await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0.hasPrefix("M") } == ["MT005;"])
    }

    @Test func newcatEightDigitReplyCarriesTheClarifier() async throws {
        // FT-891: MR read, TX clarifier on at -100 Hz, LSB, VFO (not memory), CTCSS squelch 00 (67.0 Hz).
        let (handler, mock) = try await makeYaesu(.Yaesu.ft891)
        await mock.setResponse(for: Data("MR007;".utf8), response: Data("MR00714074000-0100011010000;".utf8))
        let response = await handler.handle(.getChannel(target: "7", readOnly: 1))
        #expect(response.data[1] == "VFO: currVFO, Antenna: 0, Split: OFF")
        #expect(response.data[2].contains("Mode:   LSB"))
        #expect(response.data[4].contains("XIT: -100.0 Hz"))
        #expect(response.data[5].hasPrefix("CTCSS: 0.0Hz, CTCSSsql: 67.0Hz"))
    }

    @Test func newcatEmptyChannelAndRefusals() async throws {
        let (handler, mock) = try await makeYaesu(.Yaesu.ft991A)
        await mock.setResponse(for: Data("MT009;".utf8), response: Data("?;".utf8))
        let empty = await handler.handle(.getChannel(target: "9", readOnly: 1))
        #expect(empty.returnCode == .ok)
        #expect(empty.data[2].hasPrefix("Freq:   0.0 Hz"))
        // read_only = 0 is RIG_ENIMPL before any I/O; a channel outside the list is ENAVAIL.
        await mock.reset()
        #expect(await handler.handle(.getChannel(target: "5", readOnly: 0)).returnCode == .notImplemented)
        #expect(await handler.handle(.getChannel(target: "900", readOnly: 1)).returnCode == .notSupported)
        #expect(await handler.handle(.getChannel(target: "VFOA", readOnly: 1)).returnCode == .notSupported)
        #expect(await mock.recordedWrites.isEmpty)
    }
}

// MARK: - FTX-1 native read (ftx1_get_channel)

extension ChannelReadTests {

    private func makeFTX1() async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: .Yaesu.ftx1, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0840;".utf8))
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    @Test func ftx1ReadsTheChannelAndFetchesTheToneWithCN() async throws {
        // 14.074 MHz, RX clarifier +0150, USB, memory, TSQ (1), shift -; tone index 05 (79.7 Hz).
        let (handler, mock) = try await makeFTX1()
        await mock.setResponse(for: Data("MR00005;".utf8),
                               response: Data("MR00005014074000+015010211002;".utf8))
        await mock.setResponse(for: Data("VM0;".utf8), response: Data("VM011;".utf8))
        await mock.setResponse(for: Data("MC0;".utf8), response: Data("MC000009;".utf8))
        await mock.setResponse(for: Data("CN00;".utf8), response: Data("CN00005;".utf8))
        let response = await handler.handle(.getChannel(target: "5", readOnly: 1))
        #expect(response.returnCode == .ok)
        #expect(response.data[1] == "VFO: MEM, Antenna: 0, Split: OFF")
        #expect(response.data[2] == "Freq:   14.0740000 MHz\tMode:   USB\tWidth:   0.0 Hz")
        #expect(response.data[4].hasPrefix("Shift: -,"))
        #expect(response.data[4].contains("RIT: +150.0 Hz"))
        #expect(response.data[5].hasPrefix("CTCSS: 79.7Hz, CTCSSsql: 79.7Hz"))
        // Select the channel, read, then go back to memory channel 9.
        let sent = await writes(mock).filter { $0 != "ID;" }
        #expect(sent == ["MR00005;", "VM0;", "MC0;", "MC000005;", "CN00;", "MC000009;"])
    }

    @Test func ftx1WithoutATonePutsNothingOnTheRadioAndIgnoresReadOnly() async throws {
        let (handler, mock) = try await makeFTX1()
        await mock.setResponse(for: Data("MR00117;".utf8),
                               response: Data("MR00117007100000-000000B00000;".utf8))
        let response = await handler.handle(.getChannel(target: "117", readOnly: 0))
        #expect(response.returnCode == .ok)
        #expect(response.data[2].contains("Mode:   FMN"))
        #expect(await writes(mock).filter { $0 != "ID;" } == ["MR00117;"])
    }

    @Test func ftx1RefusesChannelsOutsideTheMemoryRange() async throws {
        let (handler, mock) = try await makeFTX1()
        #expect(await handler.handle(.getChannel(target: "500", readOnly: 1)).returnCode == .invalidParam)
        // The backend is called without a chan_list check (mem.c:851): EINVAL for every number outside 1-117.
        #expect(await handler.handle(.getChannel(target: "900", readOnly: 1)).returnCode == .invalidParam)
        #expect(await handler.handle(.getChannel(target: "VFOA", readOnly: 1)).returnCode == .invalidParam)
        #expect(await writes(mock).filter { $0 != "ID;" }.isEmpty)
    }
}

// MARK: - Kenwood native reads (kenwood_get_channel, ts2000_get_channel)

extension ChannelReadTests {

    private func makeKenwood(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID019;".utf8))
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    @Test func kenwoodGenericReadFindsASplitAndNamesTheVFO() async throws {
        // TS-850S: USB 14.074 MHz, tone flag 1, tone number 05 (kenwood38 index 5 = 82.5 Hz); transmit 14.0745 MHz LSB.
        let (handler, mock) = try await makeKenwood(.Kenwood.ts850S)
        await mock.setResponse(for: Data("MR0 05;".utf8), response: Data("MR0 050001407400020105;".utf8))
        await mock.setResponse(for: Data("MR1 05;".utf8), response: Data("MR1 050001407450010000;".utf8))
        let response = await handler.handle(.getChannel(target: "5", readOnly: 1))
        #expect(response.returnCode == .ok)
        #expect(response.data[0] == "Channel: 5, Name: ''")
        #expect(response.data[1] == "VFO: VFO, Antenna: 0, Split: ON")
        #expect(response.data[2] == "Freq:   14.0740000 MHz\tMode:   USB\tWidth:   0.0 Hz")
        #expect(response.data[3] == "txFreq: 14.0745000 MHz\ttxMode: LSB\ttxWidth: 0.0 Hz")
        #expect(response.data[5].hasPrefix("CTCSS: 82.5Hz, CTCSSsql: 0.0Hz"))
    }

    @Test func kenwoodGenericReadWithoutAToneListAndTS940Layout() async throws {
        // TS-940S: bank 0, FM from its own table, no tone list (flag set, still 0), equal transmit side = no split.
        let (handler, mock) = try await makeKenwood(.Kenwood.ts940S)
        await mock.setResponse(for: Data("MR0000;".utf8), response: Data(["MR0000", "00014200000", "5", "0", "1", "05", ";"].joined().utf8))
        await mock.setResponse(for: Data("MR1000;".utf8), response: Data(["MR1000", "00014200000", "5", "0", "1", "05", ";"].joined().utf8))
        let response = await handler.handle(.getChannel(target: "0", readOnly: 1))
        #expect(response.returnCode == .ok)
        #expect(response.data[1] == "VFO: VFO, Antenna: 0, Split: OFF")
        #expect(response.data[2].contains("Mode:   AM"))
        #expect(response.data[3] == "txFreq: 0.0 Hz\ttxMode: \ttxWidth: 0.0 Hz")
        #expect(response.data[5].hasPrefix("CTCSS: 0.0Hz"))
    }

    @Test func kenwoodEmptyChannelIsUnavailableAndWritableReadsAreRefused() async throws {
        let (handler, mock) = try await makeKenwood(.Kenwood.ts850S)
        await mock.setResponse(for: Data("MR0 07;".utf8), response: Data("MR0 070000000000000000000;".utf8))
        #expect(await handler.handle(.getChannel(target: "7", readOnly: 1)).returnCode == .notSupported)
        await mock.reset()
        #expect(await handler.handle(.getChannel(target: "7", readOnly: 0)).returnCode == .notImplemented)
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func ts2000ReadFillsEveryField() async throws {
        let (handler, mock) = try await makeKenwood(.Kenwood.ts2000)
        let reply = ["MR0005", "00145500000", "4", "0", "1", "05", "00", "000", "1", "2", "000600000", "03", "3", "SIMPLEX"].joined()
        await mock.setResponse(for: Data("MR0005;".utf8), response: Data((reply + ";").utf8))
        let tx = ["MR1005", "00145100000", "4", "0", "0", "00", "00", "000", "0", "0", "000000000", "00", "0"].joined()
        await mock.setResponse(for: Data("MR1005;".utf8), response: Data((tx + ";").utf8))
        let response = await handler.handle(.getChannel(target: "5", readOnly: 1))
        #expect(response.returnCode == .ok)
        #expect(response.data[0] == "Channel: 5, Name: 'SIMPLEX'")
        #expect(response.data[1] == "VFO: MEM, Antenna: 0, Split: ON")
        #expect(response.data[2] == "Freq:   145.5000000 MHz\tMode:   FM\tWidth:   0.0 Hz")
        #expect(response.data[3] == "txFreq: 145.1000000 MHz\ttxMode: FM\ttxWidth: 0.0 Hz")
        #expect(response.data[4].hasPrefix("Shift: -, Offset: +600.0000 kHz, Step: 12.5000 kHz"))
        #expect(response.data[5].hasPrefix("CTCSS: 79.7Hz, CTCSSsql: 0.0Hz, DCS: 0.0"))
        #expect(response.data[6].contains("TONE") && response.data[6].contains("REV"))
    }

    @Test func ts2000ReadsDCSAndRefusesAVFOTarget() async throws {
        let (handler, mock) = try await makeKenwood(.Kenwood.ts2000)
        let reply = ["MR0010", "00432100000", "2", "0", "3", "00", "00", "003", "0", "0", "000000000", "01", "0"].joined()
        await mock.setResponse(for: Data("MR0010;".utf8), response: Data((reply + ";").utf8))
        await mock.setResponse(for: Data("MR1010;".utf8), response: Data((reply + ";").utf8))
        let response = await handler.handle(.getChannel(target: "10", readOnly: 1))
        #expect(response.data[2].contains("Mode:   USB"))
        #expect(response.data[4].hasSuffix("Step: 2.5000 kHz, RIT: 0.0 Hz, XIT: 0.0 Hz"))
        #expect(response.data[5].hasSuffix("DCS: 3.1, DCSsql: 3.1"))
        #expect(await handler.handle(.getChannel(target: "VFOA", readOnly: 1)).returnCode == .invalidParam)
    }
}

// MARK: - IC-746PRO native read (ic746pro_get_channel)

extension ChannelReadTests {

    /// The IC-7400 is the same Hamlib model (`ic746pro_caps`, ic746.c:418);
    /// until wave 4 (2026-12-25) its `h` answered `RPRT -11` with no I/O.
    @Test(arguments: [RadioDefinition.Icom.ic746PRO(), .Icom.ic7400()])
    func ic746proDecodesTheRecordAtHamlibsOffsets(radio: RadioDefinition) async throws {
        let (handler, mock, address) = try await make(radio)
        var p = [UInt8](repeating: 0, count: 46)
        p[0] = 0x10                                   // split
        p[1...5] = [0x00, 0x40, 0x07, 0x07, 0x00]     // 7.074 MHz, little-endian BCD
        p[6] = 0x00; p[7] = 0x02                      // LSB, filter 2
        p[10...12] = [0x00, 0x08, 0x85]               // 88.5 Hz
        p[18...22] = [0x00, 0x00, 0x20, 0x07, 0x00]   // 7.2 MHz
        p[23] = 0x01; p[24] = 0x03                    // USB, filter 3
        p.replaceSubrange(35...43, with: Array("TESTNAME ".utf8))
        let read = frame(address, [0x1A, 0x00, 0x00, 0x05])
        await mock.setResponse(for: read, response: reply(address, [0x1A, 0x00, 0x00, 0x05] + p))
        await mock.setResponse(for: frame(address, [0x1A, 0x05, 0x14]), response: reply(address, [0x1A, 0x05, 0x14, 0x00, 0x60, 0x00]))
        let response = await handler.handle(.getChannel(target: "5", readOnly: 1))
        #expect(response.returnCode == .ok)
        #expect(response.data[0] == "Channel: 5, Name: 'TESTNAME '")
        #expect(response.data[1] == "VFO: MEM, Antenna: 0, Split: ON")
        // Filter 2 with a wide filter in the table (3 kHz) means the normal 2.4 kHz.
        #expect(response.data[2] == "Freq:   7.0740000 MHz\tMode:   LSB\tWidth:   2.4000 kHz")
        // Filter 3 is the narrow one: the first later SSB filter below 2.4 kHz.
        #expect(response.data[3] == "txFreq: 7.2000000 MHz\ttxMode: USB\ttxWidth: 0.0 Hz")
        #expect(response.data[4].hasPrefix("Shift: None, Offset: +600.0000 kHz"))
        #expect(response.data[5].hasPrefix("CTCSS: 88.5Hz, CTCSSsql: 0.0Hz"))
    }

    @Test(arguments: [RadioDefinition.Icom.ic746PRO(), .Icom.ic7400()])
    func ic746proBlankChannelIsEmptyAndWritableReadsAreRefused(radio: RadioDefinition) async throws {
        let (handler, mock, address) = try await make(radio)
        await mock.setResponse(for: frame(address, [0x1A, 0x00, 0x00, 0x09]), response: reply(address, [0x1A, 0x00, 0x00, 0x09, 0xFF]))
        let response = await handler.handle(.getChannel(target: "9", readOnly: 1))
        #expect(response.returnCode == .ok)
        #expect(response.data[0] == "Channel: 9, Name: '         '")
        #expect(response.data[2].hasPrefix("Freq:   0.0 Hz"))
        await mock.reset()
        #expect(await handler.handle(.getChannel(target: "9", readOnly: 0)).returnCode == .notImplemented)
        #expect(await mock.recordedWrites.isEmpty)
    }
}

// MARK: - PiHPSDR (pihspdr_get_channel)

extension ChannelReadTests {

    @Test func pihpsdrUsesTheTS2000FramingWithTheCommonToneLists() async throws {
        // Tone number 03 is index 2 of common_ctcss_list (71.9 Hz), where the TS-2000's own list has 74.4.
        let (handler, mock) = try await makeKenwood(.Flex.pihpsdr)
        let reply = ["MR0001", "00007074000", "1", "0", "1", "03", "00", "000", "0", "0", "000000000", "00", "0", "40M"].joined()
        await mock.setResponse(for: Data("MR0001;".utf8), response: Data((reply + ";").utf8))
        let tx = ["MR1001", "00007074000", "1", "0", "0", "00", "00", "000", "0", "0", "000000000", "00", "0"].joined()
        await mock.setResponse(for: Data("MR1001;".utf8), response: Data((tx + ";").utf8))
        let response = await handler.handle(.getChannel(target: "1", readOnly: 1))
        #expect(response.returnCode == .ok)
        #expect(response.data[0] == "Channel: 1, Name: '40M'")
        #expect(response.data[1] == "VFO: MEM, Antenna: 0, Split: OFF")
        #expect(response.data[2].contains("Mode:   LSB"))
        #expect(response.data[5].hasPrefix("CTCSS: 71.9Hz"))
    }

    /// The rigctld line itself: `h 1 1` reaches pihspdr_get_channel's read
    /// (pihpsdr.c:304-305, "Can get Channel: Y") and answers the content, not
    /// RPRT -11. A VFO target is refused with RPRT -1 before any I/O, as the
    /// TS-2000 routine refuses it.
    @Test func pihpsdrGetChannelLineAnswersTheChannel() async throws {
        let (handler, mock) = try await makeKenwood(.Flex.pihpsdr)
        let reply = ["MR0001", "00007074000", "1", "0", "0", "00", "00", "000", "0", "0", "000000000", "00", "0", "FT8"].joined()
        await mock.setResponse(for: Data("MR0001;".utf8), response: Data((reply + ";").utf8))
        let tx = ["MR1001", "00007074000", "1", "0", "0", "00", "00", "000", "0", "0", "000000000", "00", "0"].joined()
        await mock.setResponse(for: Data("MR1001;".utf8), response: Data((tx + ";").utf8))
        let response = await handler.handle(try RigctldRequest.parse("h 1 1", parser: RigctldCommandParser()))
        #expect(response.returnCode == .ok)
        #expect(response.data.first == "Channel: 1, Name: 'FT8'")
        await mock.reset()
        let vfo = await handler.handle(try RigctldRequest.parse("h VFOA 1", parser: RigctldCommandParser()))
        #expect(vfo.returnCode == .invalidParam)
        #expect(await mock.recordedWrites.isEmpty)
    }
}

// MARK: - FTX-1 native write (ftx1_set_channel)

extension ChannelReadTests {

    @Test func ftx1WritesThroughVFOBAndCommitsWithBM() async throws {
        let (handler, mock) = try await makeFTX1()
        await mock.setResponse(for: Data("FB;".utf8), response: Data("FB007100000;".utf8))
        await mock.setResponse(for: Data("MD1;".utf8), response: Data("MD12;".utf8))
        // 145.5 MHz FM, shift -, RIT +120 Hz, tone 88.5 Hz with squelch (TSQ).
        let body = ["145500000", "FM", "-", "120", "0", "885", "885"]
        let response = await handler.handle(.setChannel(target: "5", body: body))
        #expect(response.returnCode == .ok)
        let sent = await writes(mock).filter { $0 != "ID;" }
        #expect(sent == [
            "FB;", "MD1;", "MC100005;", "VM000;", "FB145500000;", "MD14;",
            "CT12;", "CN10008;", "OS12;",
            "CF10010000;", "CF10020000;", "CF101+0120;", "BM;",
            "CF10000000;", "CF10020000;", "CT10;", "FB007100000;", "MD12;",
        ])
    }

    @Test func ftx1WriteRejectsAModeItCannotStoreAndAChannelOutOfRange() async throws {
        let (handler, mock) = try await makeFTX1()
        let body = ["14074000", "WFM", "None", "0", "0", "0", "0"]
        #expect(await handler.handle(.setChannel(target: "5", body: body)).returnCode == .invalidParam)
        #expect(await handler.handle(.setChannel(target: "500", body: ["14074000", "USB", "None", "0", "0", "0", "0"])).returnCode == .invalidParam)
        #expect(await writes(mock).filter { $0 != "ID;" }.isEmpty)
    }
}
