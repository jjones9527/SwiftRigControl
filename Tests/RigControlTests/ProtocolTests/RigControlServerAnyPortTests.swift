import Foundation
import Testing
@testable import RigControl

/// `start(port: 0)` lets the system choose a free port and `port` reports
/// it. Before, `port` reported `0` and the caller could not find the server.
@Suite struct RigControlServerAnyPortTests {

    @Test func portZeroReportsTheChosenPortAndServesIt() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let server = RigControlServer(rigController: rig)
        try await server.start(port: 0)
        defer { Task { await server.stop() } }

        let port = try #require(await server.port)
        #expect(port != 0)
        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        #expect(try await client.request("T 0").contains("RPRT 0"))

        await server.stop()
        #expect(await server.port == nil)
    }

    /// Two servers on port 0 get different ports.
    @Test func twoServersOnPortZeroDoNotShare() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        let first = RigControlServer(rigController: rig)
        let second = RigControlServer(rigController: rig, listenAddress: RigControlServer.loopbackAddress)
        try await first.start(port: 0)
        try await second.start(port: 0)
        defer { Task { await first.stop(); await second.stop() } }
        #expect(await first.port != second.port)
    }
}
