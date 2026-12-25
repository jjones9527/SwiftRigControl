import Foundation
import Testing
@testable import RigControl

/// Mic gain, compressor level, monitor gain and VOX gain on Icom CI-V go out
/// as the nearest code, as Hamlib's `icom_set_level` sends them
/// (`icom_level_code`, `rigs/icom/icom.c:3405-3418`, used at `icom.c:3781`
/// at ba5c3640c; sub-commands `S_LVL_MICGAIN 0x0b`, `S_LVL_COMP 0x0e`,
/// `S_LVL_MON 0x15`, `S_LVL_VOXGAIN 0x16`, `icom_defs.h:270-281`). Through
/// v1.5.0 the percentage was truncated, so 50% was `01 27` and read back 49%.
/// The percent IF shift (`14 04`) follows them after v1.6.0 (it truncated too); it has
/// no Hamlib counterpart (RIG_LEVEL_IF is the raw code, `l IF` / `L IF`).
/// Mock-tested only.
@Suite struct IcomSecondaryLevelRoundingTests {

    struct Level: Sendable, CustomTestStringConvertible {
        let name: String
        let rigctl: String
        let sub: UInt8
        let set: @Sendable (RigController, Int) async throws -> Void
        let get: @Sendable (RigController) async throws -> Int
        var testDescription: String { name }
    }

    static let levels: [Level] = [
        Level(name: "mic gain", rigctl: "MICGAIN", sub: 0x0B,
              set: { try await $0.setMicGain($1) }, get: { try await $0.micGain() }),
        Level(name: "compressor", rigctl: "COMP", sub: 0x0E,
              set: { try await $0.setCompressorLevel($1) }, get: { try await $0.compressorLevel() }),
        Level(name: "monitor gain", rigctl: "MONITOR_GAIN", sub: 0x15,
              set: { try await $0.setMonitorGain($1) }, get: { try await $0.monitorGain() }),
        Level(name: "VOX gain", rigctl: "VOXGAIN", sub: 0x16,
              set: { try await $0.setVOXGain($1) }, get: { try await $0.voxGain() }),
    ]

    /// The percent IF shift: API only. Its bridge token `IF_SHIFT` is ours,
    /// and Hamlib's `IF` is the raw code (see `bridgeIFIsTheRawCode`).
    static let ifShift = Level(name: "IF shift", rigctl: "IF_SHIFT", sub: 0x04,
                               set: { try await $0.setIFShift($1) }, get: { try await $0.ifShift() })

    /// The hardware-verified Icoms; each has its own CI-V address.
    static let radios: [RadioDefinition] = [.Icom.ic7100(), .Icom.ic7600(), .Icom.ic9700()]

    struct Case: Sendable, CustomTestStringConvertible {
        let radio: RadioDefinition
        let level: Level
        var testDescription: String { "\(radio.model) \(level.name)" }
    }

    static let cases: [Case] = radios.flatMap { radio in levels.map { Case(radio: radio, level: $0) } }
    /// IF shift only where `14 04` exists (``RigCapabilities/supportsIFShift``);
    /// the bench radios have twin PBT and refuse it (IcomIFShiftGateTests).
    static let ifShiftRadios: [RadioDefinition] = [.Icom.ic703(), .Icom.ic910H()]
    static let apiCases: [Case] = cases + ifShiftRadios.map { Case(radio: $0, level: ifShift) }

    private func connect(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        return (rig, mock, await proto.civAddress)
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }

    // MARK: - Public API (0-100 percent)

    /// 0, 1 and 50 used to truncate (1% was `00 02`, 50% was `01 27`).
    @Test(arguments: apiCases)
    func percentGoesOutAsTheNearestCode(_ c: Case) async throws {
        let (rig, mock, address) = try await connect(c.radio)
        for (percent, bcd) in [(0, [UInt8(0x00), 0x00]), (1, [0x00, 0x03]), (50, [0x01, 0x28]),
                               (99, [0x02, 0x52]), (100, [0x02, 0x55])] {
            let sent = frame(address, [0x14, c.level.sub] + bcd)
            await mock.setResponse(for: sent, response: reply(address, [0xFB]))
            try await c.level.set(rig, percent)
            #expect(await mock.recordedWrites.last == sent, "\(percent)%")
        }
    }

    /// A read is the nearest percent of `code / 255` (Hamlib reads
    /// `(float) code / 255`, `icom.c:4942`). Truncating read 127 as 49%.
    @Test(arguments: apiCases)
    func readIsTheNearestPercent(_ c: Case) async throws {
        let (rig, mock, address) = try await connect(c.radio)
        for (bcd, percent) in [([UInt8(0x00), 0x00], 0), ([0x00, 0x05], 2), ([0x01, 0x27], 50),
                               ([0x01, 0x28], 50), ([0x02, 0x55], 100)] {
            await mock.setResponse(for: frame(address, [0x14, c.level.sub]),
                                   response: reply(address, [0x14, c.level.sub] + bcd))
            #expect(try await c.level.get(rig) == percent, "\(bcd)")
        }
    }

    /// set(50) then get() is 50: the radio holds the code it was sent.
    @Test(arguments: apiCases)
    func setThenGetRoundTrips(_ c: Case) async throws {
        let (rig, mock, address) = try await connect(c.radio)
        let sent = frame(address, [0x14, c.level.sub, 0x01, 0x28])
        await mock.setResponse(for: sent, response: reply(address, [0xFB]))
        await mock.setResponse(for: frame(address, [0x14, c.level.sub]),
                               response: reply(address, [0x14, c.level.sub, 0x01, 0x28]))
        try await c.level.set(rig, 50)
        #expect(await mock.recordedWrites.last == sent)
        #expect(try await c.level.get(rig) == 50)
    }

    /// Every percentage reads back as itself: codes are 2.55 apart, so the
    /// nearest code is always nearest to its own percentage.
    @Test func everyPercentRoundTripsThroughItsCode() throws {
        for percent in 0...100 {
            let code = try #require(HamlibLevelCode.code(for: Double(percent) / 100))
            #expect(IcomCIVProtocol.percent(fromLevelCode: code) == percent, "\(percent)% -> \(code)")
        }
    }

    /// Outside 0...100 is refused before anything is written, as
    /// ``RigController/setPower(_:)`` refuses it, rather than clamped.
    @Test(arguments: apiCases)
    func outOfRangePercentIsRefused(_ c: Case) async throws {
        let (rig, mock, _) = try await connect(c.radio)
        for percent in [-1, 101, 255] {
            let error = await #expect(throws: RigError.self) { try await c.level.set(rig, percent) }
            guard case .invalidParameter? = error else {
                Issue.record("\(percent)%: expected invalidParameter, got \(String(describing: error))")
                continue
            }
        }
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// The IC-910H takes VOX gain through `1A 02` (`S_MEM_VOXGAIN`,
    /// `icom.c:4074-4085` at ba5c3640c), not `14 16`.
    @Test func ic910hVOXGainUsesTheMemoryCommand() async throws {
        let (rig, mock, address) = try await connect(.Icom.ic910H())
        let sent = frame(address, [0x1A, 0x02, 0x01, 0x28])
        await mock.setResponse(for: sent, response: reply(address, [0xFB]))
        try await rig.setVOXGain(50)
        #expect(await mock.recordedWrites == [sent])
        await mock.setResponse(for: frame(address, [0x1A, 0x02]), response: reply(address, [0x1A, 0x02, 0x01, 0x27]))
        #expect(try await rig.voxGain() == 50)
        #expect(try await rig.level(.voxGain) == Double(Float(127) / 255))
    }

    // MARK: - rigctld bridge

    private func session(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, RigController, MockSerialTransport, UInt8) {
        let (rig, mock, address) = try await connect(radio)
        return (RigctldCommandHandler(rigController: rig), rig, mock, address)
    }

    /// `L <level> 0.5` puts the same frame on the wire as the API's 50%.
    @Test(arguments: cases)
    func bridgeSetMatchesTheAPIFrame(_ c: Case) async throws {
        let (handler, rig, mock, address) = try await session(c.radio)
        let sent = frame(address, [0x14, c.level.sub, 0x01, 0x28])
        await mock.setResponse(for: sent, response: reply(address, [0xFB]))
        #expect(await handler.handle(.setLevel(name: c.level.rigctl, value: "0.5")).returnCode == .ok)
        try await c.level.set(rig, 50)
        #expect(await mock.recordedWrites == [sent, sent])
    }

    /// The bridge sends the fraction's own code, not a rounded percentage:
    /// 0.333 × 255 = 84.9 is `00 85`; 33% would be `00 84`.
    @Test(arguments: cases)
    func bridgeSendsTheFractionsCode(_ c: Case) async throws {
        let (handler, _, mock, address) = try await session(c.radio)
        for (value, bcd) in [("0.333", [UInt8(0x00), 0x85]), ("1.0019", [0x02, 0x55]), ("-0.0019", [0x00, 0x00])] {
            let sent = frame(address, [0x14, c.level.sub] + bcd)
            await mock.setResponse(for: sent, response: reply(address, [0xFB]))
            #expect(await handler.handle(.setLevel(name: c.level.rigctl, value: value)).returnCode == .ok, "\(value)")
            #expect(await mock.recordedWrites.last == sent, "\(value)")
        }
    }

    /// A value whose nearest code is off 0 ... 255 is `RPRT -1` and nothing
    /// is written (icom_level_code returns -RIG_EINVAL).
    @Test(arguments: cases)
    func bridgeRefusesOutOfRange(_ c: Case) async throws {
        let (handler, _, mock, _) = try await session(c.radio)
        for value in ["1.003", "-0.003", "50", "nan"] {
            let response = await handler.handle(.setLevel(name: c.level.rigctl, value: value))
            #expect(response.returnCode == .invalidParam, "\(value)")
            #expect(response.formatDefault() == "RPRT -1\n", "\(value)")
        }
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// `l <level>` prints `code / 255` with `%f`, as rigctl does: code 128 is
    /// 0.501961, code 127 is 0.498039 (the percent path printed 0.500000 and
    /// 0.490000).
    @Test(arguments: cases)
    func bridgeReadIsHamlibsFraction(_ c: Case) async throws {
        let (handler, _, mock, address) = try await session(c.radio)
        for (bcd, text) in [([UInt8(0x01), 0x28], "0.501961"), ([0x01, 0x27], "0.498039"), ([0x02, 0x55], "1.000000")] {
            await mock.setResponse(for: frame(address, [0x14, c.level.sub]),
                                   response: reply(address, [0x14, c.level.sub] + bcd))
            let response = await handler.handle(.getLevel(name: c.level.rigctl))
            #expect(response.returnCode == .ok)
            #expect(response.formatDefault() == "\(text)\n", "\(bcd)")
        }
    }

    /// Hamlib's `L IF` / `l IF` on Icom is the raw code as an integer
    /// (RIG_LEVEL_IF is not a float, `icom.c:3758-3761`, `3845` at
    /// ba5c3640c), so 128 is `14 04 01 28` and reads back `128`. The IC-703
    /// declares RIG_LEVEL_IF (`ic703.c:37`); the IC-7600 does not, and the
    /// IC-7100's declaration is overridden (IcomIFShiftGateTests).
    @Test func bridgeIFIsTheRawCode() async throws {
        let (handler, _, mock, address) = try await session(.Icom.ic703())
        let sent = frame(address, [0x14, 0x04, 0x01, 0x28])
        await mock.setResponse(for: sent, response: reply(address, [0xFB]))
        #expect(await handler.handle(.setLevel(name: "IF", value: "128")).returnCode == .ok)
        #expect(await mock.recordedWrites == [sent])
        await mock.setResponse(for: frame(address, [0x14, 0x04]), response: reply(address, [0x14, 0x04, 0x01, 0x28]))
        #expect(await handler.handle(.getLevel(name: "IF")).formatDefault() == "128\n")
    }

    /// The bridge's own `IF_SHIFT` token is the percent API as a fraction:
    /// 0.5 is the centre code 128, read back as 0.500000.
    @Test func bridgeIFShiftTokenCentresOn128() async throws {
        let (handler, _, mock, address) = try await session(.Icom.ic703())
        let sent = frame(address, [0x14, 0x04, 0x01, 0x28])
        await mock.setResponse(for: sent, response: reply(address, [0xFB]))
        #expect(await handler.handle(.setLevel(name: "IF_SHIFT", value: "0.5")).returnCode == .ok)
        #expect(await mock.recordedWrites == [sent])
        await mock.setResponse(for: frame(address, [0x14, 0x04]), response: reply(address, [0x14, 0x04, 0x01, 0x28]))
        #expect(await handler.handle(.getLevel(name: "IF_SHIFT")).formatDefault() == "0.500000\n")
    }
}
