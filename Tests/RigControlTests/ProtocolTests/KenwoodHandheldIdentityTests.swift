import Foundation
import Testing
@testable import RigControl

/// kenwood_open's `ID` probe at connect (Hamlib ba5c3640c kenwood.c:1519-1783)
/// for the TH/TM backends that open with it: TH-D74/D75, TM-V71(A),
/// TH-F6A/F7E. The TH-D72 (`thd72_open`) and TM-D710(G) (`tmd710_open`) send
/// none. A wrong radio does not fail the connect ("continue anyways",
/// kenwood.c:1774-1782); no answer ends the connect-time exchange.
@Suite struct KenwoodHandheldIdentityTests {

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }

    private func connected(_ radio: RadioDefinition, script: [String: String])
        async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        for (command, reply) in script { await mock.setResponse(for: Self.cr(command), response: Self.cr(reply)) }
        try await rig.connect()
        return (rig, mock)
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    @Test func parseStripsIDAndOneSpace() {
        #expect(KenwoodIdentityProbe.parse("ID TH-F6") == .identified("TH-F6"))
        #expect(KenwoodIdentityProbe.parse("IDTM-V71") == .identified("TM-V71"))
        #expect(KenwoodIdentityProbe.parse("ID") == .identified(""))
        #expect(KenwoodIdentityProbe.parse("?") == .refused)
        #expect(KenwoodIdentityProbe.parse("N") == .refused)
    }

    @Test(arguments: [
        (RadioDefinition.Kenwood.thF6A, "TH-F6"), (.Kenwood.thF7E, "TH-F7"),
    ])
    func thfRecordsTheIdentity(radio: RadioDefinition, id: String) async throws {
        let (rig, mock) = try await connected(
            radio, script: ["ID": "ID \(id)", "AI": "AI 0", "BC": "BC 0", "VMC 0": "VMC 0,0"])
        #expect(await writes(mock) == ["ID\r", "AI\r", "AI0\r", "ID\r", "BC\r", "VMC 0\r"])
        let thf = try #require(await rig.rawProtocol as? THFamilyCAT)
        #expect(await thf.identityAtConnect == .identified(id))
    }

    @Test func wrongRadioStillConnectsAndReadsTheBand() async throws {
        // A TH-F7E answering a TH-F6A definition: Hamlib continues.
        let (rig, mock) = try await connected(.Kenwood.thF6A,
                                              script: ["ID": "ID TH-F7", "BC": "BC 1", "VMC 1": "VMC 1,0"])
        #expect(await rig.isConnected)
        #expect(await rig.lastSelectedVFO() == .b)
        #expect(await writes(mock) == ["ID\r", "BC\r", "VMC 1\r"])
        let thf = try #require(await rig.rawProtocol as? THFamilyCAT)
        #expect(await thf.identityAtConnect == .identified("TH-F7"))
    }

    @Test func refusedIDStillReadsTheBand() async throws {
        let (rig, mock) = try await connected(.Kenwood.tmV71,
                                              script: ["ID": "?", "BC": "BC 1,0", "VM 1": "VM 1,0"])
        #expect(await rig.lastSelectedVFO() == .b)
        #expect(await writes(mock) == ["ID\r", "BC\r", "VM 1\r"])
        let tm = try #require(await rig.rawProtocol as? TMFamilyCAT)
        #expect(await tm.identityAtConnect == .refused)
    }

    @Test(arguments: [RadioDefinition.Kenwood.thd74, .Kenwood.thd75, .Kenwood.tmV71, .Kenwood.thF6A])
    func noAnswerStopsAfterTheProbeOnBandA(radio: RadioDefinition) async throws {
        // No script: the mock's default reply is not a CR-terminated line.
        let (rig, mock) = try await connected(radio, script: [:])
        #expect(await rig.isConnected)
        #expect(await writes(mock) == ["ID\r"])
        #expect(await rig.lastSelectedVFO() == .a)
    }

    @Test func thd74RecordsItsIdentity() async throws {
        let (rig, _) = try await connected(.Kenwood.thd74, script: ["ID": "ID TH-D74", "BC": "BC 0"])
        let thd = try #require(await rig.rawProtocol as? THD72Protocol)
        #expect(await thd.identityAtConnect == .identified("TH-D74"))
    }

    @Test(arguments: [
        (RadioDefinition.Kenwood.thd72A, ["BC 0": "BC 0"]),
        (.Kenwood.tmD710, ["BC": "BC 0,0", "VM 0": "VM 0,0"]),
    ])
    func backendsWithTheirOwnOpenSendNoID(radio: RadioDefinition, script: [String: String]) async throws {
        let (_, mock) = try await connected(radio, script: script)
        #expect(await !writes(mock).contains("ID\r"))
    }
}
