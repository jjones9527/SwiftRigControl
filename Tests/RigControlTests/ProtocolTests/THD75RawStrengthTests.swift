import Foundation
import Testing
@testable import RigControl

/// TH-D75 RAWSTR, `thd75_get_level` (thd74.c:1467). Mock-tested only.
@Suite struct THD75RawStrengthTests {
    private func make(_ radio: RadioDefinition, reply: String?) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        if let reply { await mock.setResponse(for: Data("SM 0\r".utf8), response: Data((reply + "\r").utf8)) }
        return (rig, mock)
    }

    @Test(arguments: [0, 3, 5])
    func readsTheBandMeter(bars: Int) async throws {
        let (rig, mock) = try await make(.Kenwood.thd75, reply: "SM 0,\(bars)")
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.getLevel(name: "RAWSTR")).data == [String(bars)])
        #expect(await mock.recordedWrites == [Data("SM 0\r".utf8)])
    }

    @Test(arguments: ["SM 0,6", "SM 1,3", "SM 0,", "SM0,3", "?"])
    func rejectsMalformedReplies(reply: String) async throws {
        let (rig, _) = try await make(.Kenwood.thd75, reply: reply)
        await #expect(throws: RigError.self) { _ = try await rig.signalStrength(cached: false) }
    }

    @Test func theD72StillHasNoMeter() async throws {
        let (rig, mock) = try await make(.Kenwood.thd72, reply: nil)
        await #expect(throws: RigError.self) { _ = try await rig.signalStrength(cached: false) }
        #expect(await mock.recordedWrites.isEmpty)
    }
}
