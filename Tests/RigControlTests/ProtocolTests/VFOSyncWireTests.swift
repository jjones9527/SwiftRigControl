import Foundation
import Testing
@testable import RigControl

/// `RIG_FUNC_SYNC` (VFO tracking). Frames follow Hamlib's icom.c and newcat.c.
@Suite struct VFOSyncWireTests {

    @Test func onlyTheDualReceiverModelsOfferIt() {
        for radio in [RadioDefinition.Icom.ic7610(), .Icom.ic7760(), .Yaesu.ftdx101D, .Yaesu.ftdx101MP] {
            #expect(radio.capabilities.supportedFunctions.contains(.vfoSync), "\(radio.fullName)")
        }
        #expect(!RadioDefinition.Icom.ic7300().capabilities.supportedFunctions.contains(.vfoSync))
        #expect(!RadioDefinition.Yaesu.ftdx10.capabilities.supportedFunctions.contains(.vfoSync))
    }

    @Test func ftdx101SendsAndReadsSY() async throws {
        let rig = try RigController(radio: .Yaesu.ftdx101D, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0681;".utf8))
        try await rig.setFunction(.vfoSync, enabled: true)
        try await rig.setFunction(.vfoSync, enabled: false)
        let writes = await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
        #expect(writes == ["SY1;", "SY0;"])
        await mock.setResponse(for: Data("SY;".utf8), response: Data("SY1;".utf8))
        #expect(try await rig.getFunction(.vfoSync))
    }

    @Test func ic7610Sends165E() async throws {
        let rig = try RigController(radio: .Icom.ic7610(), connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let set = Data([0xFE, 0xFE, 0x98, 0xE0, 0x16, 0x5E, 0x01, 0xFD])
        await mock.setResponse(for: set, response: Data([0xFE, 0xFE, 0xE0, 0x98, 0xFB, 0xFD]))
        try await rig.setFunction(.vfoSync, enabled: true)
        #expect(await mock.recordedWrites.contains(set))
    }
}
