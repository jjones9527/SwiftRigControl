import Foundation
import Testing
@testable import RigControl

/// FT-100 meter block (`ft100.c:976-1062`) and FT-1000MP meter selectors
/// (`ft1000mp.c:1566-1660`). Mock-tested only.
@Suite struct YaesuLegacyMeterBlockTests {
    private static let ft100Read = Data([0, 0, 0, 0, 0xF7])

    private func ft100(_ block: [UInt8]) async throws -> (YaesuFT100CAT, MockTransport) {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ft100.createProtocol(transport: mock) as? YaesuFT100CAT)
        try await radio.connect()
        await mock.reset()
        await mock.setChunkedResponse([Data(block)])
        return (radio, mock)
    }

    // [switch1, fwd, rev, S, mic, squelch, switch2, temp, alc]
    private static let block: [UInt8] = [0, 100, 25, 120, 51, 102, 0, 0, 255]

    @Test func ft100SWRFromForwardAndReverse() async throws {
        let (radio, mock) = try await ft100(Self.block)
        // f = sqrt(25 / 100) = 0.5 -> 3.
        #expect(try await radio.getSWR().swrRatio == 3.0)
        #expect(await mock.recordedWrites == [Self.ft100Read])
    }

    @Test func ft100NoForwardPowerIsZeroAndFullReflectionIsInfinite() async throws {
        var (radio, _) = try await ft100([0, 0, 9, 0, 0, 0, 0, 0, 0])
        #expect(try await radio.getSWR().swrRatio == 0)
        (radio, _) = try await ft100([0, 50, 50, 0, 0, 0, 0, 0, 0])
        #expect(try await radio.getSWR().swrRatio == .infinity)
    }

    @Test func ft100ALCAndStrengthUseTheirBytes() async throws {
        var (radio, _) = try await ft100(Self.block)
        #expect(try await radio.getALC().normalized == 1.0)
        (radio, _) = try await ft100(Self.block)
        let strength = try await radio.getSignalStrength()
        #expect(strength.raw == 120)
        #expect(strength.calibratedDBRelativeToS9 == 0)   // FT100_STR_CAL: 120 is S9
    }

    @Test func ft100MeterSourcedLevels() async throws {
        let (radio, _) = try await ft100(Self.block)
        #expect(await radio.meterSourcedLevelNames() == ["RFPOWER", "MICGAIN", "SQL"])
        #expect(try await radio.meterSourcedLevel("RFPOWER") == 100.0 / 255)
    }

    @Test func ft100RigctldLevelsAndMask() async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ft100.createProtocol(transport: mock) as? YaesuFT100CAT)
        let definition = RadioDefinition(manufacturer: .yaesu, model: "FT-100 Meter Test", defaultBaudRate: 4800,
                                         capabilities: RadioDefinition.Yaesu.ft100.capabilities,
                                         protocolFactory: { _ in radio })
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connect()
        await mock.reset()
        await mock.setChunkedResponse([Data(Self.block), Data(Self.block)])
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.getLevel(name: "MICGAIN")).data == ["0.200000"])
        #expect(await handler.handle(.getLevel(name: "SQL")).data == ["0.400000"])
        let mask = await handler.hamlibLevelMasks().get
        for bit in [5, 12, 13, 28, 29] { #expect(mask & (UInt64(1) << UInt64(bit)) != 0) }
    }

    // MARK: FT-1000MP

    @Test func ft1000mpLevelsReadTheSelectorByte() async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ft1000MP.createProtocol(transport: mock) as? YaesuFT1000MPCAT)
        try await radio.connect()
        await mock.reset()
        await mock.setChunkedResponse([Data([51, 0, 0, 0, 0]), Data([0xFF, 0, 0, 0, 0]), Data([80, 0, 0, 0, 0])])
        #expect(try await radio.meterSourcedLevel("RFPOWER") == 0.2)
        #expect(try await radio.meterSourcedLevel("MICGAIN") == 1.0)
        #expect(try await radio.meterSourcedLevel("CWPITCH") == 80)
        #expect(await mock.recordedWrites == [
            Data([0x80, 0x80, 0x80, 0x80, 0xF7]), Data([0x86, 0x86, 0x86, 0x86, 0xF7]),
            Data([0xF1, 0xF1, 0xF1, 0xF1, 0xF7]),
        ])
        #expect(await radio.meterSourcedLevelNames() == ["RFPOWER", "COMP", "MICGAIN", "CWPITCH"])
    }
}

/// FTDX-101 TEMP_METER (`newcat.c:5489`, `6038`; declared in `ftdx101.h:62`). Mock-tested only.
@Suite struct YaesuTempMeterTests {
    @Test(arguments: [RadioDefinition.Yaesu.ftdx101D, .Yaesu.ftdx101MP])
    func readsRM9AsPercentOf255(definition: RadioDefinition) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Data("RM9;".utf8), response: Data("RM9128000;".utf8))
        #expect(await radio.meterSourcedLevelNames() == ["TEMP_METER"])
        let celsius = try await radio.meterSourcedLevel("TEMP_METER")
        #expect(abs(celsius - 128.0 / 255 * 100) < 1e-9)
        #expect(await mock.recordedWrites == [Data("RM9;".utf8)])
    }

    @Test func otherNewcatRadiosDeclareNone() async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ftdx10.createProtocol(transport: mock) as? YaesuCATProtocol)
        #expect(await radio.meterSourcedLevelNames().isEmpty)
    }
}
