import Foundation
import Testing
@testable import RigControl

/// `get_vfo` follows Hamlib `rig_get_vfo`: backend readback where the radio
/// reports its selection, otherwise the VFO last set with `set_vfo`. It used
/// to answer `VFOA` unconditionally.
@Suite struct RigctldGetVFOTests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    @Test func radioWithoutReadbackReportsLastSelection() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.getVFO).data == ["VFOA"])
        #expect(await handler.handle(.setVFO(vfo: "VFOB")).returnCode == .ok)
        #expect(await handler.handle(.getVFO).data == ["VFOB"])
    }

    @Test func kenwoodReadsReceiveVFOFromIF() async throws {
        let rig = try RigController(radio: .Kenwood.ts590SG, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        var fields = Array(repeating: Character("0"), count: 38)
        fields[0] = "I"; fields[1] = "F"; fields[30] = "1"
        await mock.setResponse(for: Self.ascii("IF;"), response: Self.ascii(String(fields) + ";"))
        #expect(try await rig.currentVFO() == .b)
        #expect(await RigctldCommandHandler(rigController: rig).handle(.getVFO).data == ["VFOB"])
    }

    @Test func yaesuDualReceiverReportsMainSubNames() async throws {
        let rig = try RigController(radio: .Yaesu.ftdx101D, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Self.ascii("VS;"), response: Self.ascii("VS1;"))
        #expect(await RigctldCommandHandler(rigController: rig).handle(.getVFO).data == ["Sub"])
    }

    @Test func yaesuWithoutVSFallsBackToLastSelection() async throws {
        let rig = try RigController(radio: .Yaesu.ft991A, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        // FT-991 has no VS in Hamlib's newcat table (newcat.c:595).
        #expect(try await rig.currentVFO() == .a)
        #expect(!(await mock.recordedWrites.contains(Self.ascii("VS;"))))
    }
}
