import Foundation
import Testing
@testable import RigControl

/// Mock tests for the shared Icom level, power and memory entry points and
/// the Elecraft power and memory ones (project review 2026-12-08, T2/T3),
/// which only the env-gated hardware suites or nothing reached.
/// Sub-commands are checked against Hamlib `icom_defs.h:260-270` (S_LVL_*),
/// `:77` (C_CLR_MEM) and `:393` (S_MEM_CNTNT) at 75706af. Mock-tested only.
@Suite struct IcomElecraftPowerLevelMemoryTests {

    // MARK: - Icom harness

    private func icom(_ radio: RadioDefinition = .Icom.ic7600()) async throws
        -> (IcomCIVProtocol, MockSerialTransport, UInt8)
    {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        return (proto, mock, await proto.civAddress)
    }

    private static func frame(_ address: UInt8, _ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD])
    }

    private static func reply(_ address: UInt8, _ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD])
    }

    private static func expectInvalid(_ error: RigError?, sourceLocation: SourceLocation = #_sourceLocation) {
        guard case .invalidResponse? = error else {
            Issue.record("expected invalidResponse, got \(String(describing: error))", sourceLocation: sourceLocation)
            return
        }
    }

    // MARK: - Icom 0x14 levels

    struct Level: Sendable, CustomTestStringConvertible {
        let name: String
        let sub: UInt8
        let set: @Sendable (IcomCIVProtocol, UInt8) async throws -> Void
        let get: @Sendable (IcomCIVProtocol) async throws -> UInt8
        var testDescription: String { name }
    }

    static let levels: [Level] = [
        Level(name: "AF", sub: 0x01, set: { try await $0.setAFLevel($1) }, get: { try await $0.getAFLevel() }),
        Level(name: "RF gain", sub: 0x02, set: { try await $0.setRFGain($1) }, get: { try await $0.getRFGain() }),
        Level(name: "squelch", sub: 0x03, set: { try await $0.setSquelch($1) }, get: { try await $0.getSquelch() }),
        Level(name: "NR", sub: 0x06, set: { try await $0.setNRLevel($1) }, get: { try await $0.getNRLevel() }),
        Level(name: "CW pitch", sub: 0x09, set: { try await $0.setCWPitch($1) }, get: { try await $0.getCWPitch() }),
        Level(name: "RF power", sub: 0x0A,
              set: { try await $0.setRFPowerLevel($1) }, get: { try await $0.getRFPowerLevel() }),
        Level(name: "mic gain", sub: 0x0B, set: { try await $0.setMicGain($1) }, get: { try await $0.getMicGain() }),
    ]

    /// Writes are `14 sub` plus four BCD digits, most significant first
    /// (128 = `01 28`, 255 = `02 55`), as Hamlib `to_bcd_be` sends them.
    @Test(arguments: levels)
    func levelWritesAreBigEndianBCD(_ level: Level) async throws {
        let (proto, mock, address) = try await icom()
        for (value, bcd) in [(UInt8(0), [UInt8(0x00), 0x00]), (128, [0x01, 0x28]), (255, [0x02, 0x55])] {
            let sent = Self.frame(address, [0x14, level.sub] + bcd)
            await mock.setResponse(for: sent, response: Self.reply(address, [0xFB]))
            try await level.set(proto, value)
            #expect(await mock.recordedWrites.last == sent, "\(level.name) \(value)")
        }
    }

    @Test(arguments: levels)
    func levelReadsDecodeBigEndianBCD(_ level: Level) async throws {
        let (proto, mock, address) = try await icom()
        await mock.setResponse(for: Self.frame(address, [0x14, level.sub]),
                               response: Self.reply(address, [0x14, level.sub, 0x02, 0x13]))
        #expect(try await level.get(proto) == 213)
    }

    @Test(arguments: levels)
    func rejectedLevelWriteThrows(_ level: Level) async throws {
        let (proto, mock, address) = try await icom()
        await mock.setResponse(for: Self.frame(address, [0x14, level.sub, 0x01, 0x00]),
                               response: Self.reply(address, [0xFA]))
        await #expect(throws: RigError.self) { try await level.set(proto, 100) }
    }

    /// A one-byte level reply is malformed; it must not decode as a value.
    @Test(arguments: levels)
    func shortLevelReplyIsInvalid(_ level: Level) async throws {
        let (proto, mock, address) = try await icom()
        await mock.setResponse(for: Self.frame(address, [0x14, level.sub]),
                               response: Self.reply(address, [0x14, level.sub, 0x02]))
        Self.expectInvalid(await #expect(throws: RigError.self) { _ = try await level.get(proto) })
    }

    // MARK: - Icom setPower / getPower (percent of rated output)

    /// `setPower` takes a percentage and sends `percent × 255 / 100` on
    /// `14 0A` (Hamlib `icom.c:3558` sends the fraction × 255). Values
    /// outside 0...100 are clamped, so a direct protocol call can never ask
    /// for more than full power.
    @Test func setPowerSendsAFractionOf255AndClamps() async throws {
        let (proto, mock, address) = try await icom()
        for (percent, bcd) in [(50, [UInt8(0x01), 0x27]), (100, [0x02, 0x55]), (150, [0x02, 0x55]),
                               (-10, [0x00, 0x00])] {
            let sent = Self.frame(address, [0x14, 0x0A] + bcd)
            await mock.setResponse(for: sent, response: Self.reply(address, [0xFB]))
            try await proto.setPower(percent)
            #expect(await mock.recordedWrites.last == sent, "\(percent)%")
        }
    }

    @Test func rejectedSetPowerThrowsCommandFailed() async throws {
        let (proto, mock, address) = try await icom()
        await mock.setResponse(for: Self.frame(address, [0x14, 0x0A, 0x01, 0x27]),
                               response: Self.reply(address, [0xFA]))
        let error = await #expect(throws: RigError.self) { try await proto.setPower(50) }
        guard case .commandFailed? = error else { Issue.record("\(String(describing: error))"); return }
    }

    /// Reads convert back to a percentage, rounding down: 127/255 is 49%,
    /// so a 50% write reads back as 49%.
    @Test func getPowerReadsAPercentage() async throws {
        let (proto, mock, address) = try await icom()
        let query = Self.frame(address, [0x14, 0x0A])
        for (bcd, percent) in [([UInt8(0x01), 0x27], 49), ([0x02, 0x55], 100), ([0x00, 0x00], 0)] {
            await mock.setResponse(for: query, response: Self.reply(address, [0x14, 0x0A] + bcd))
            #expect(try await proto.getPower() == percent)
        }
        // A reply for another level is refused rather than read as power.
        await mock.setResponse(for: query, response: Self.reply(address, [0x14, 0x01, 0x01, 0x27]))
        Self.expectInvalid(await #expect(throws: RigError.self) { _ = try await proto.getPower() })
    }

    // MARK: - Icom memory channels (1A 00, 0B)

    private static let ft8 = MemoryChannel(number: 5, frequency: 14_074_000, mode: .usb, name: "FT8")

    /// A write is `1A 00` and the channel as big-endian BCD. The layout
    /// after the channel number is this library's own, not checked against
    /// a manual or Hamlib (Hamlib emulates channel writes on these radios),
    /// so only the header is locked here. A read cannot decode that layout
    /// either: see the 2026-12-08 review follow-up on `getMemoryChannel`.
    @Test func memoryWriteStartsWithTheChannelHeader() async throws {
        let (proto, mock, address) = try await icom()
        await mock.setChunkedResponse([Self.reply(address, [0xFB])])
        try await proto.setMemoryChannel(Self.ft8)
        let written = try #require(await mock.recordedWrites.last)
        #expect(Array(written.prefix(8)) == [0xFE, 0xFE, address, 0xE0, 0x1A, 0x00, 0x00, 0x05])
    }

    @Test func rejectedMemoryWriteThrows() async throws {
        let (proto, mock, address) = try await icom()
        await mock.setChunkedResponse([Self.reply(address, [0xFA])])
        await #expect(throws: RigError.self) { try await proto.setMemoryChannel(Self.ft8) }
    }

    /// The channel field is four BCD digits. Through v1.4.1 the number was
    /// reduced modulo 10 000, so writing or clearing channel 10050 reached
    /// channel 50, and a negative number trapped. Now both are refused
    /// before anything is sent.
    @Test(arguments: [10_050, 10_000, -1])
    func channelNumbersTheFieldCannotCarryAreRefused(_ number: Int) async throws {
        let (proto, mock, _) = try await icom()
        let channel = MemoryChannel(number: number, frequency: 14_074_000, mode: .usb)
        let errors = [
            await #expect(throws: RigError.self) { try await proto.setMemoryChannel(channel) },
            await #expect(throws: RigError.self) { try await proto.clearMemoryChannel(number) },
            await #expect(throws: RigError.self) { _ = try await proto.getMemoryChannel(number) },
        ]
        for error in errors {
            guard case .invalidParameter? = error else { Issue.record("\(String(describing: error))"); continue }
        }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func emptyChannelReadThrowsCommandFailed() async throws {
        let (proto, mock, address) = try await icom()
        await mock.setResponse(for: Self.frame(address, [0x1A, 0x00, 0x00, 0x07]),
                               response: Self.reply(address, [0xFA]))
        let error = await #expect(throws: RigError.self) { _ = try await proto.getMemoryChannel(7) }
        guard case .commandFailed? = error else { Issue.record("\(String(describing: error))"); return }
    }

    @Test func truncatedChannelReadIsInvalid() async throws {
        let (proto, mock, address) = try await icom()
        await mock.setResponse(for: Self.frame(address, [0x1A, 0x00, 0x00, 0x07]),
                               response: Self.reply(address, [0x1A, 0x00, 0x00, 0x07, 0x00, 0x40, 0x07, 0x14]))
        Self.expectInvalid(await #expect(throws: RigError.self) { _ = try await proto.getMemoryChannel(7) })
    }

    /// Clear is `0B` and the channel as big-endian BCD (C_CLR_MEM).
    @Test func clearSendsMemoryClearAndChecksTheAck() async throws {
        let (proto, mock, address) = try await icom()
        let sent = Self.frame(address, [0x0B, 0x00, 0x42])
        await mock.setResponse(for: sent, response: Self.reply(address, [0xFB]))
        try await proto.clearMemoryChannel(42)
        #expect(await mock.recordedWrites.last == sent)

        await mock.setResponse(for: sent, response: Self.reply(address, [0xFA]))
        await #expect(throws: RigError.self) { try await proto.clearMemoryChannel(42) }
    }

    @Test(arguments: [
        ("IC-7600", RadioDefinition.Icom.ic7600(), 100),
        ("IC-7100", RadioDefinition.Icom.ic7100(), 109),
        ("IC-9700", RadioDefinition.Icom.ic9700(), 109),
    ])
    func memoryChannelCountForTheVerifiedRadios(name: String, radio: RadioDefinition, count: Int) async throws {
        let (proto, mock, _) = try await icom(radio)
        #expect(try await proto.getMemoryChannelCount() == count, "\(name)")
        #expect(await mock.recordedWrites.isEmpty)
    }

    // MARK: - Elecraft

    private static func ascii(_ s: String) -> Data { s.data(using: .ascii)! }

    private func elecraft(_ definition: RadioDefinition) async throws -> (MockTransport, ElecraftProtocol) {
        let mock = MockTransport()
        let proto = try #require(definition.createProtocol(transport: mock) as? ElecraftProtocol)
        try await proto.connect()
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID017;"))
        return (mock, proto)
    }

    private func sent(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites.map { String(data: $0, encoding: .ascii) ?? "" }
    }

    /// K3-family `PC` is watts, clamped to 0...maxPower (Hamlib
    /// `k3_set_level` RIG_LEVEL_RFPOWER, `k3.c:2023-2027`), so a direct
    /// protocol call cannot ask for more than the radio's rating or send a
    /// negative field.
    @Test(arguments: [
        ("K3", RadioDefinition.Elecraft.k3, 200, "PC100;"),
        ("K3", RadioDefinition.Elecraft.k3, -5, "PC000;"),
        ("KX3", RadioDefinition.Elecraft.kx3, 100, "PC015;"),
        ("KX2", RadioDefinition.Elecraft.kx2, -1, "PC000;"),
    ])
    func k3FamilyPowerIsClampedToTheRating(name: String, radio: RadioDefinition, watts: Int,
                                           wire: String) async throws {
        let (mock, proto) = try await elecraft(radio)
        try await proto.setPower(watts)
        #expect(await sent(mock).first == wire, "\(name) \(watts) W")
    }

    /// `PS;` answers `PS1;` when on (KIO2 Pgmrs Ref rev E, PS). Anything
    /// else, or no answer, reads as off.
    @Test func powerStateReadsPS1AsOn() async throws {
        let (mock, proto) = try await elecraft(.Elecraft.k3)
        await mock.setResponse(for: Self.ascii("PS;"), response: Self.ascii("PS1;"))
        #expect(try await proto.getPowerState())
        await mock.setResponse(for: Self.ascii("PS;"), response: Self.ascii("PS0;"))
        #expect(try await proto.getPowerState() == false)
        await mock.setShouldThrowOnRead(true)
        #expect(try await proto.getPowerState() == false)
    }

    /// Elecraft CAT has no memory clear; the call throws and sends nothing.
    @Test func memoryClearIsUnsupportedAndSendsNothing() async throws {
        let (mock, proto) = try await elecraft(.Elecraft.k3)
        await #expect(throws: RigError.self) { try await proto.clearMemoryChannel(1) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func memoryRecallRefusesOutOfRangeChannelsBeforeSending() async throws {
        let (mock, proto) = try await elecraft(.Elecraft.k3)
        for number in [0, 1000] {
            let channel = MemoryChannel(number: number, frequency: 14_074_000, mode: .usb)
            await #expect(throws: RigError.self) { try await proto.setMemoryChannel(channel) }
        }
        #expect(await mock.recordedWrites.isEmpty)
    }
}
