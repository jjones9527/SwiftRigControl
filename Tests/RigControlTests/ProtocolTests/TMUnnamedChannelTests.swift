import Foundation
import Testing
@testable import RigControl

/// TM-D710(G) / TM-V71(A) channels without a name. Hamlib's
/// `tmd710_get_memory_name` (tmd710.c:893-918 at ba5c3640c) fails the whole read
/// for an empty name; the memory export keeps the channel with no name instead,
/// and the rigctld read keeps Hamlib's failure. Mock-tested only.
@Suite struct TMUnnamedChannelTests {

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }

    private static let record = "ME 005,0145500000,4,1,0,1,0,0,08,08,000,00600000,0,0145500000,0,0"

    private func make(_ radio: RadioDefinition, name: String) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Self.cr("ME 005"), response: Self.cr(Self.record))
        await mock.setResponse(for: Self.cr("MN 005"), response: Self.cr(name))
        return (rig, mock)
    }

    @Test(arguments: [RadioDefinition.Kenwood.tmD710, .Kenwood.tmV71], ["MN 005,", "MN 005, ", "N"])
    func exportKeepsAnUnnamedChannel(radio: RadioDefinition, name: String) async throws {
        let (rig, mock) = try await make(radio, name: name)
        let export = try await rig.exportMemoryChannels(5...5)
        #expect(export.skipped.isEmpty)
        #expect(export.channelSet.channels == [MemoryChannel(number: 5, frequency: 145_500_000, mode: .fm,
                                                   toneFrequency: 88.5, duplexOffset: 600_000)])
        // Nothing beyond Hamlib's two reads.
        #expect(await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) } == ["ME 005\r", "MN 005\r"])
    }

    @Test(arguments: [("MN 005,", RigctldProtocol.ReturnCode.rejected), ("N", .notSupported)])
    func bridgeReadKeepsHamlibsFailure(name: String, code: RigctldProtocol.ReturnCode) async throws {
        let (rig, _) = try await make(.Kenwood.tmV71, name: name)
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.getChannel(target: "5", readOnly: 1)).returnCode == code)
    }

    @Test func nameParsingFollowsTheScanFormat() throws {
        #expect(try TMFamilyCAT.memoryName(from: "MN 005,RPTR", allowsMissing: false) == "RPTR")
        #expect(try TMFamilyCAT.memoryName(from: "MN 005,RPT 2", allowsMissing: false) == "RPT")
        #expect(try TMFamilyCAT.memoryName(from: "MN 005,", allowsMissing: true) == "")
        #expect(try TMFamilyCAT.memoryName(from: "N", allowsMissing: true) == "")
        #expect(throws: RigError.self) { try TMFamilyCAT.memoryName(from: "MN 005,", allowsMissing: false) }
        // A malformed reply is a failure either way.
        #expect(throws: RigError.self) { try TMFamilyCAT.memoryName(from: "?", allowsMissing: true) }
        #expect(throws: RigError.self) { try TMFamilyCAT.memoryName(from: "MN 005", allowsMissing: true) }
    }
}
