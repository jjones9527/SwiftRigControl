import Foundation
import Testing
@testable import RigControl

/// FT-817/818, FT-857 and FT-897 TX meters (`ft817.c:1065-1112`, `ft857.c:927-956`,
/// `ft897.c:853-985`). Mock-tested only.
@Suite struct YaesuPortableTXMeterTests {
    private static let txStatus = Data([0, 0, 0, 0, 0xF7])
    private static let txMeter = Data([0, 0, 0, 0, 0xBD])
    private static let readFrequency = Data([0, 0, 0, 0, 0x03])

    private func connect(_ definition: RadioDefinition) async throws -> (YaesuPortableCAT, MockTransport) {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? YaesuPortableCAT)
        try await radio.connect()
        await mock.reset()
        return (radio, mock)
    }

    // MARK: FT-817 / FT-818

    @Test func ft817KeyedReadsBarsAndConvertsThroughTheTables() async throws {
        let (radio, mock) = try await connect(.Yaesu.ft817)
        // power 4 bars (1.7 W), ALC 2 (40), SWR 3 (2.13).
        await mock.setChunkedResponse([Data([0x00]), Data([0x42, 0x30])])
        let power = try await radio.getRFPowerOut()
        #expect(power.physicalValue == 1.7)
        #expect(power.watts == 1.7)
        #expect(await mock.recordedWrites == [Self.txStatus, Self.txMeter])

        await mock.setChunkedResponse([Data([0x00]), Data([0x42, 0x30])])
        #expect(try await radio.getALC().physicalValue == 40)
        await mock.setChunkedResponse([Data([0x00]), Data([0x42, 0x30])])
        #expect(try await radio.getSWR().swrRatio == 2.13)
    }

    @Test func ft817UnkeyedReturnsTheLastValueAnyLevelProduced() async throws {
        let (radio, mock) = try await connect(.Yaesu.ft817)
        await mock.setChunkedResponse([Data([0xFF])])
        #expect(try await radio.getSWR().swrRatio == 0)             // nothing read yet
        await mock.setChunkedResponse([Data([0x00]), Data([0x80, 0x00])])
        #expect(try await radio.getRFPowerOut().watts == 5.0)       // 8 bars
        await mock.setChunkedResponse([Data([0xFF])])
        #expect(try await radio.getSWR().swrRatio == 5.0)           // Hamlib's shared `p->swr` quirk
        #expect(await mock.recordedWrites.filter { $0 == Self.txMeter }.count == 1)
    }

    @Test func ft817PowerBeyondTheTableClampsToFiveWatts() async throws {
        let (radio, mock) = try await connect(.Yaesu.ft818)
        await mock.setChunkedResponse([Data([0x00]), Data([0xF0, 0x00])])
        #expect(try await radio.getRFPowerOut().physicalValue == 5.0)
    }

    // MARK: FT-857

    @Test(arguments: [(UInt64(14_074_000), 1.0), (146_520_000, 2.0), (446_000_000, 5.0)])
    func ft857PowerIsDividedByBand(fixture: (UInt64, Double)) async throws {
        let (radio, mock) = try await connect(.Yaesu.ft857D)
        let bcd = YaesuBinaryFrame.encodeBCDBigEndian8(fixture.0 / 10)
        // 8 bars = 100 W table value; the VHF/UHF dividers apply.
        await mock.setChunkedResponse([Data([0x08]), Data(bcd + [0x01])])
        let reading = try await radio.getRFPowerOut()
        #expect(reading.watts == 100 / fixture.1)
        #expect(await mock.recordedWrites == [Self.txStatus, Self.readFrequency])
    }

    @Test func ft857UnkeyedIsZeroAndReadsNoFrequency() async throws {
        let (radio, mock) = try await connect(.Yaesu.ft857)
        await mock.setChunkedResponse([Data([0xFF])])
        #expect(try await radio.getRFPowerOut().watts == 0)
        #expect(await mock.recordedWrites == [Self.txStatus])
        await #expect(throws: RigError.self) { _ = try await radio.getSWR() }
        await #expect(throws: RigError.self) { _ = try await radio.getALC() }
    }

    // MARK: FT-897

    @Test func ft897KeyedPowerSWRAndALC() async throws {
        let (radio, mock) = try await connect(.Yaesu.ft897D)
        await mock.setChunkedResponse([Data([0x0F])])
        let power = try await radio.getRFPowerOut()
        #expect(power.normalized == 1.0)
        #expect(power.watts == nil)

        await mock.setChunkedResponse([Data([0x4A])])             // bit 6: high SWR
        #expect(try await radio.getSWR().swrRatio == 30)
        await mock.setChunkedResponse([Data([0x0A])])
        #expect(try await radio.getSWR().swrRatio == 1)

        await mock.setChunkedResponse([Data([0x00]), Data([0x90, 0x00])])
        #expect(try await radio.getALC().physicalValue == 9)      // BD byte 0 high nibble
    }

    @Test func ft897UnkeyedIsZero() async throws {
        let (radio, mock) = try await connect(.Yaesu.ft897)
        await mock.setChunkedResponse([Data([0xFF]), Data([0xFF]), Data([0xFF])])
        #expect(try await radio.getRFPowerOut().normalized == 0)
        #expect(try await radio.getSWR().swrRatio == 0)
        #expect(try await radio.getALC().physicalValue == 0)
        #expect(await mock.recordedWrites == Array(repeating: Self.txStatus, count: 3))
    }

    @Test func unsupportedMetersThrowAndOtherPortablesHaveNone() async throws {
        let (radio, _) = try await connect(.Yaesu.ft817)
        await #expect(throws: RigError.self) { _ = try await radio.getComp() }
        await #expect(throws: RigError.self) { _ = try await radio.getVoltage() }
        // The advertised meters follow Hamlib's declarations.
        #expect(RadioDefinition.Yaesu.ft817.capabilities.supportsRFPowerMeter)
        #expect(!RadioDefinition.Yaesu.ft818.capabilities.supportsRFPowerMeter)
        #expect(RadioDefinition.Yaesu.ft897D.capabilities.supportsSWRMeter)
        #expect(!RadioDefinition.Yaesu.ft857D.capabilities.supportsSWRMeter)
    }

    // MARK: rigctld

    @Test func rigctldGetLevelsReturnTheMeterValues() async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ft817.createProtocol(transport: mock) as? YaesuPortableCAT)
        let definition = RadioDefinition(manufacturer: .yaesu, model: "FT-817 Meter Test", defaultBaudRate: 9600,
                                         capabilities: RadioDefinition.Yaesu.ft817.capabilities,
                                         protocolFactory: { _ in radio })
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connect()
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        // RFPOWER and RFPOWER_METER_WATTS are the watts table value on the FT-817.
        await mock.setChunkedResponse([Data([0x00]), Data([0x42, 0x30]), Data([0x00]), Data([0x42, 0x30])])
        #expect(await handler.handle(.getLevel(name: "RFPOWER")).data == ["1.700000"])
        #expect(await handler.handle(.getLevel(name: "RFPOWER_METER_WATTS")).data == ["1.700000"])
        let mask = await handler.hamlibLevelMasks().get
        #expect(mask & (UInt64(1) << 39) != 0)       // RFPOWER_METER_WATTS
        #expect(mask & (UInt64(1) << 32) == 0)       // no RFPOWER_METER
        #expect(mask & (UInt64(1) << 28) != 0)       // SWR
        #expect(mask & (UInt64(1) << 29) != 0)       // ALC
    }
}
