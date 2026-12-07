import Foundation
import Testing
@testable import RigControl

/// `set_mem` / `get_mem` (rigctld `E` / `e`): Icom `icom_set_mem`, Kenwood
/// `kenwood_set_mem` / `kenwood_get_mem` / `kenwood_get_mem_if`, newcat
/// `newcat_get_mem` and the FTX-1 pair, all from Hamlib `bdd8272`.
/// Mock-tested only; no differential and no hardware.
@Suite struct MemorySelectionTests {

    private func connect(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0670;".utf8))
        return (rig, mock)
    }

    private func text(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
    }

    // MARK: Icom

    @Test func icomSendsBigEndianBCDOneOrTwoBytes() async throws {
        let rig = try RigController(radio: .Icom.ic7600(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        let address = await proto.civAddress
        let ack = Data([0xFE, 0xFE, 0xE0, address, 0xFB, 0xFD])
        for (channel, body) in [(5, [0x05]), (99, [0x99]), (100, [0x01, 0x00]), (123, [0x01, 0x23])] as [(Int, [UInt8])] {
            let wire = Data([0xFE, 0xFE, address, 0xE0, 0x08] + body + [0xFD])
            await mock.setResponse(for: wire, response: ack)
            try await rig.selectMemoryChannel(channel)
            #expect(await mock.recordedWrites.last == wire, "channel \(channel)")
        }
    }

    @Test func icomCannotReadTheChannelAndRejectsUnencodableNumbers() async throws {
        let rig = try RigController(radio: .Icom.ic7600(), connection: .mock)
        try await rig.connect()
        await #expect(throws: RigError.self) { _ = try await rig.selectedMemoryChannel() }
        await #expect(throws: RigError.self) { try await rig.selectMemoryChannel(10_000) }
        await #expect(throws: RigError.self) { try await rig.selectMemoryChannel(-1) }
    }

    // MARK: Kenwood

    @Test func kenwoodSelectsWithMCSpaceTwoDigits() async throws {
        let (rig, mock) = try await connect(.Kenwood.ts2000)
        try await rig.selectMemoryChannel(7)
        try await rig.selectMemoryChannel(100)
        #expect(await text(mock).filter { $0.hasPrefix("MC") } == ["MC 07;", "MC 100;"])
    }

    @Test func kenwoodReadsMCReply() async throws {
        let (rig, mock) = try await connect(.Kenwood.ts2000)
        await mock.setResponse(for: Data("MC;".utf8), response: Data("MC 05;".utf8))
        #expect(try await rig.selectedMemoryChannel() == 5)
        await mock.setResponse(for: Data("MC;".utf8), response: Data("MC0AB;".utf8))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.selectedMemoryChannel() }
    }

    @Test func ts990sNamesTheReceiver() async throws {
        let (rig, mock) = try await connect(.Kenwood.ts990S)
        try await rig.selectMemoryChannel(12, vfo: .b)
        await mock.setResponse(for: Data("CB;".utf8), response: Data("CB0;".utf8))
        try await rig.selectMemoryChannel(3)
        #expect(await text(mock).filter { $0.hasPrefix("MN") } == ["MN1012;", "MN0003;"])
        await mock.setResponse(for: Data("MN1;".utf8), response: Data("MN1045;".utf8))
        #expect(try await rig.selectedMemoryChannel(vfo: .sub) == 45)
    }

    @Test func ifBasedModelsReadCharacters26And27() async throws {
        let (rig, mock) = try await connect(.Kenwood.ts450S)
        // IF + 11 freq + 4 step + 6 rit + rit/xit + 0 + (26..27) channel + rest.
        let reply = "IF00014074000" + "0000" + "000000" + "00" + "0" + "07" + "000000000"
        #expect(reply.count == 37, "fixture length")
        await mock.setResponse(for: Data("IF;".utf8), response: Data((reply + ";").utf8))
        #expect(try await rig.selectedMemoryChannel() == 7)
        await mock.setResponse(for: Data("IF;".utf8), response: Data("IF0001;".utf8))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.selectedMemoryChannel() }
    }

    @Test func kenwoodRejectsOutOfRangeChannels() async throws {
        let (rig, mock) = try await connect(.Kenwood.ts2000)
        await #expect(throws: RigError.self) { try await rig.selectMemoryChannel(1000) }
        #expect(await text(mock).isEmpty)
    }

    // MARK: Yaesu

    @Test func newcatReadsTheCursor() async throws {
        let (rig, mock) = try await connect(.Yaesu.ft991A)
        await mock.setResponse(for: Data("MC;".utf8), response: Data("MC017;".utf8))
        #expect(try await rig.selectedMemoryChannel() == 17)
        #expect(await text(mock) == ["MC;"])
    }

    @Test func newcatValidatesTheChannelThenSelectsAndJumpsBack() async throws {
        // FT-991A: MT read (newcat.c:7963), MC%03d, then VM toggle (newcat.c:7498).
        let (rig, mock) = try await connect(.Yaesu.ft991A)
        await mock.setResponse(for: Data("MT005;".utf8), response: Data("MT005014074000+0000002000000;".utf8))
        try await rig.selectMemoryChannel(5)
        #expect(await text(mock).filter { !$0.hasPrefix("ID") } == ["MT005;", "MC005;", "VM;"])
    }

    @Test func newcatUsesMRWhereHamlibDoes() async throws {
        let (rig, mock) = try await connect(.Yaesu.ft891)
        await mock.setResponse(for: Data("MR007;".utf8), response: Data("MR00714074000+0000002000000;".utf8))
        try await rig.selectMemoryChannel(7)
        #expect(await text(mock).first == "MR007;")
    }

    @Test func newcatRefusesEmptyOutOfRangeAndVFOB() async throws {
        let (rig, mock) = try await connect(.Yaesu.ft991A)
        // A rejected read is an empty channel: nothing is selected.
        await mock.setResponse(for: Data("MT009;".utf8), response: Data("?;".utf8))
        await #expect(throws: RigError.self) { try await rig.selectMemoryChannel(9) }
        #expect(await text(mock).filter { $0.hasPrefix("MC") }.isEmpty)
        await mock.reset()
        await #expect(throws: RigError.self) { try await rig.selectMemoryChannel(500) }
        await #expect(throws: RigError.self) { try await rig.selectMemoryChannel(5, vfo: .b) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func ftx1UsesSixDigitsAndReceiverDigit() async throws {
        let (rig, mock) = try await connect(.Yaesu.ftx1)
        try await rig.selectMemoryChannel(5)
        await #expect(throws: RigError.self) { try await rig.selectMemoryChannel(118) }
        await mock.setResponse(for: Data("MC0;".utf8), response: Data("MC000005;".utf8))
        await mock.setResponse(for: Data("MC1;".utf8), response: Data("MC000117;".utf8))
        #expect(try await rig.selectedMemoryChannel() == 5)
        #expect(try await rig.selectedMemoryChannel(vfo: .b) == 117)
        #expect(await text(mock).filter { $0.hasPrefix("MC") } == ["MC000005;", "MC0;", "MC1;"])
    }

    // MARK: Gating

    @Test func radiosWithoutHamlibCallbacksDoNotAdvertiseSelection() async throws {
        let (k2, _) = try await connect(.Elecraft.k2)
        #expect(await !k2.canSelectMemoryChannel)
        await #expect(throws: RigError.self) { try await k2.selectMemoryChannel(1) }
        let (icom, _) = try await connect(.Icom.ic7600())
        #expect(await icom.canSelectMemoryChannel)
        #expect(await !icom.canReadSelectedMemoryChannel)
    }

    // MARK: rigctld

    @Test func rigctldSetAndGetMem() async throws {
        let (rig, mock) = try await connect(.Kenwood.ts2000)
        let handler = RigctldCommandHandler(rigController: rig)
        let parser = RigctldCommandParser()
        #expect(await handler.handle(try parser.parse("E 9")).returnCode == .ok)
        await mock.setResponse(for: Data("MC;".utf8), response: Data("MC 09;".utf8))
        let reply = await handler.handle(try parser.parse("e"))
        #expect(reply.formatDefault() == "9\n")
        #expect(RigctldWireFormat.labels(for: try parser.parse("e")) == ["Memory#"])
        #expect(throws: (any Error).self) { _ = try parser.parse("E") }
        let (k2, _) = try await connect(.Elecraft.k2)
        #expect(await RigctldCommandHandler(rigController: k2).handle(try parser.parse("E 1")).returnCode != .ok)
    }
}
