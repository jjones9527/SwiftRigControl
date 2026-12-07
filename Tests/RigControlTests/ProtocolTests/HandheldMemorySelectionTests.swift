import Foundation
import Testing
@testable import RigControl

/// `set_mem` / `get_mem` for the Kenwood handhelds and mobiles: `th_set_mem`
/// (th.c:1700), `thd72_set_mem` (thd72.c:1225), `thd74_set_mem` (thd74.c:1890)
/// and `tmd710_set_mem` (tmd710.c:2146), Hamlib `bdd8272`. Mock-tested only.
@Suite struct HandheldMemorySelectionTests {

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }

    private func connect(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (rig, mock)
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: TH-F6A / TH-F7E

    @Test(arguments: [RadioDefinition.Kenwood.thF6A, .Kenwood.thF7E])
    func thFamilyEntersMemoryModeThenSelects(radio: RadioDefinition) async throws {
        let (rig, mock) = try await connect(radio)
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 0,0"))
        await mock.setResponse(for: Self.cr("VMC 0,1"), response: Self.cr("VMC 0,1"))
        await mock.setResponse(for: Self.cr("MC 0,012"), response: Self.cr("MC 0,012"))
        try await rig.selectMemoryChannel(12)
        #expect(await writes(mock) == ["BC\r", "VMC 0,1\r", "MC 0,012\r"])
    }

    @Test func thFamilyReadsTheChannelAndReturnsToTheBand() async throws {
        let (rig, mock) = try await connect(.Kenwood.thF6A)
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 1,0"))
        await mock.setResponse(for: Self.cr("VMC 1,1"), response: Self.cr("VMC 1,1"))
        await mock.setResponse(for: Self.cr("MC 0"), response: Self.cr("MC 0,045"))
        await mock.setResponse(for: Self.cr("BC 1"), response: Self.cr("BC 1"))
        #expect(try await rig.selectedMemoryChannel() == 45)
        #expect(await writes(mock) == ["BC\r", "VMC 1,1\r", "MC 0\r", "BC 1\r"])
    }

    @Test func thFamilyUsesBandOneForVFOB() async throws {
        let (rig, mock) = try await connect(.Kenwood.thF7E)
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 0,0"))
        await mock.setResponse(for: Self.cr("VMC 0,1"), response: Self.cr("VMC 0,1"))
        await mock.setResponse(for: Self.cr("MC 1,003"), response: Self.cr("MC 1,003"))
        try await rig.selectMemoryChannel(3, vfo: .b)
        #expect(await writes(mock).last == "MC 1,003\r")
    }

    // MARK: TH-D72 / TH-D74 / TH-D75

    @Test(arguments: [RadioDefinition.Kenwood.thd72, .Kenwood.thd72A, .Kenwood.thd74, .Kenwood.thd75])
    func thD7xSelectsOnTheSelectedBand(radio: RadioDefinition) async throws {
        let (rig, mock) = try await connect(radio)
        await mock.setResponse(for: Self.cr("MR 0,017"), response: Self.cr("MR 0,017"))
        try await rig.selectMemoryChannel(17)
        #expect(await writes(mock) == ["MR 0,017\r"])
    }

    @Test(arguments: [RadioDefinition.Kenwood.thd72, .Kenwood.thd74])
    func thD7xReadsTheChannel(radio: RadioDefinition) async throws {
        let (rig, mock) = try await connect(radio)
        await mock.setResponse(for: Self.cr("MR 1"), response: Self.cr("MR 1,250"))
        #expect(try await rig.selectedMemoryChannel(vfo: .b) == 250)
        #expect(await writes(mock) == ["MR 1\r"])
    }

    @Test func thD74RejectsAReplyForTheWrongBand() async throws {
        let (rig, mock) = try await connect(.Kenwood.thd74)
        await mock.setResponse(for: Self.cr("MR 0"), response: Self.cr("MR 1,250"))
        await #expect(throws: RigError.self) { _ = try await rig.selectedMemoryChannel() }
        _ = mock
    }

    @Test func thD7xRefusesOutOfRangeWithoutIO() async throws {
        let (rig, mock) = try await connect(.Kenwood.thd74)
        await #expect(throws: RigError.self) { try await rig.selectMemoryChannel(1000) }
        await #expect(throws: RigError.self) { try await rig.selectMemoryChannel(-1) }
        #expect(await writes(mock).isEmpty)
    }

    // MARK: TM-D710 / TM-V71

    @Test(arguments: [RadioDefinition.Kenwood.tmD710, .Kenwood.tmV71])
    func tmReadsTheControlBandThenSelects(radio: RadioDefinition) async throws {
        let (rig, mock) = try await connect(radio)
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 1,1"))
        await mock.setResponse(for: Self.cr("MR 1,099"), response: Self.cr("MR 1,099"))
        try await rig.selectMemoryChannel(99)
        #expect(await writes(mock) == ["BC\r", "MR 1,099\r"])
    }

    @Test func tmReadsTheChannel() async throws {
        let (rig, mock) = try await connect(.Kenwood.tmD710)
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 0,0"))
        await mock.setResponse(for: Self.cr("MR 0"), response: Self.cr("MR 0,123"))
        #expect(try await rig.selectedMemoryChannel() == 123)
    }
}
