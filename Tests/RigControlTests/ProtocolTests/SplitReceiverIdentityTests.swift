import Foundation
import Testing
@testable import RigControl

@Suite struct SplitReceiverIdentityTests {
    @Test(arguments: [
        (RadioDefinition.Kenwood.ts990S, "Sub", "Main"),
        (.Yaesu.ftdx101D, "Sub", "Sub"),
        (.Yaesu.ftdx101MP, "Sub", "Sub"),
        (.Yaesu.ftx1, "Sub", "Sub"),
        (.Yaesu.ftdx10, "VFOB", "VFOB"),
        (.Yaesu.ft710, "VFOB", "VFOB"),
    ], [false, true])
    func bridgePreservesModelTransmitIdentity(fixture: (RadioDefinition, String, String), split: Bool) async throws {
        let rig = try RigController(radio: fixture.0, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let status = split ? "1;" : "0;"
        await mock.setResponse(for: Data("TB;".utf8), response: Data(("TB" + status).utf8))
        // Selecting Sub with CB must not change TS-990's split-off TX identity.
        await mock.setResponse(for: Data("CB;".utf8), response: Data("CB1;".utf8))
        await mock.setResponse(for: Data("ST;".utf8), response: Data(("ST" + status).utf8))
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT1;".utf8))
        let response = await RigctldCommandHandler(rigController: rig).handle(.getSplitVFO)
        let expectedName = split ? fixture.1 : fixture.2
        #expect(response.formatDefault() == "\(split ? 1 : 0)\n\(expectedName)\nRPRT 0\n")
        if fixture.0.model == "TS-990S" {
            #expect(await mock.recordedWrites == [Data("TB;".utf8)])
        }
        await rig.disconnect()
    }

    @Test(arguments: [false, true])
    func ts890ControllerCanReadMemorySplitWithoutInventingVFO(split: Bool) async throws {
        let rig = try RigController(radio: .Kenwood.ts890S, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT3;".utf8))
        await mock.setResponse(for: Data("TB;".utf8), response: Data((split ? "TB1;" : "TB0;").utf8))
        #expect(try await rig.isSplitEnabled() == split)
        let response = await RigctldCommandHandler(rigController: rig).handle(.getSplitVFO)
        #expect(response.returnCode != .ok)
        #expect(await mock.recordedWrites == [Data("TB;".utf8), Data("FT;".utf8)])
        await rig.disconnect()
    }
}
