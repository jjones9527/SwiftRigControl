import Foundation
import Testing
@testable import RigControl

@Suite struct PortableAntennaReadTests {
    private static let bandCases: [(RadioDefinition, VFO, UInt8)] =
        [RadioDefinition.Yaesu.ft817, RadioDefinition.Yaesu.ft818].flatMap { definition in
            [VFO.a, VFO.b].flatMap { vfo in
                [UInt8(0), 1, 9, 10, 11, 12, 13, 14].map { (definition, vfo, $0) }
            }
        }

    @Test(arguments: bandCases)
    func bandAndParityMapping(fixture: (RadioDefinition, VFO, UInt8)) async throws {
        let (definition, vfo, rawBand) = fixture
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? YaesuPortableCAT)
        try await radio.connectAnsweringK2()
        await mock.reset()
        let bands = (vfo == .a ? rawBand : rawBand << 4)
        let band = Int(rawBand) + (definition.model == "FT-817" && rawBand >= 2 ? 1 : 0)
        let bit = band < 10 ? 0 : band - 9
        await mock.setChunkedResponse([Data([0xff, bands]), Data([UInt8(1 << bit), 0])])
        #expect(try await radio.antennaRouting(vfo: vfo) == .init(selected: 2, transmit: nil, receive: nil))
        #expect(await mock.recordedWrites == [Data([0,0x59,0,0,0xbb]), Data([0,0x7a,0,0,0xbb])])
    }

    @Test func currentVFOAndReadOnlySetter() async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ft818.createProtocol(transport: mock) as? YaesuPortableCAT)
        try await radio.connectAnsweringK2()
        await mock.reset()
        await mock.setChunkedResponse([Data([1,0]), Data([0,0xd0]), Data([0,0xff])])
        #expect(try await radio.getAntenna() == 1)
        #expect(await mock.recordedWrites.first == Data([0,0x55,0,0,0xbb]))
        await mock.reset()
        await #expect(throws: RigError.self) { try await radio.selectAntenna(2) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func otherPortableModelsDoNotReadEEPROM() async throws {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.Yaesu.ft857D.createProtocol(transport: mock) as? YaesuPortableCAT)
        try await radio.connectAnsweringK2()
        await mock.reset()
        await #expect(throws: RigError.self) { _ = try await radio.getAntenna() }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test(arguments: [RadioDefinition.Kenwood.thF6A, .Kenwood.thF7E])
    func handheldUsesCRAndNativeEcho(definition: RadioDefinition) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? THFamilyCAT)
        try await radio.connectAnsweringK2()
        await mock.reset()
        await mock.setResponse(for: Data("ANT 1\r".utf8), response: Data("ANT 1\r".utf8))
        await mock.setResponse(for: Data("ANT\r".utf8), response: Data("ANT 1\r".utf8))
        try await radio.selectAntenna(2)
        #expect(try await radio.getAntenna() == 2)
        #expect(await mock.recordedWrites == [Data("ANT 1\r".utf8), Data("ANT\r".utf8)])
        await mock.reset()
        await #expect(throws: RigError.self) { try await radio.selectAntenna(3) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test(arguments: [RadioDefinition.Elecraft.kx2, .Elecraft.kx3])
    func singlePortElecraftReadsAN(definition: RadioDefinition) async throws {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? ElecraftProtocol)
        try await radio.connectAnsweringK2()
        await mock.reset()
        await mock.setResponse(for: Data("AN;".utf8), response: Data("AN1;".utf8))
        #expect(try await radio.getAntenna() == 1)
    }
}
