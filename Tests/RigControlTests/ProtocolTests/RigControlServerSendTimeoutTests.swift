import Darwin
import Foundation
import Testing
@testable import RigControl

/// A client that stops reading is closed after the send timeout, and the
/// other clients carry on (Hamlib rigctld `SO_SNDTIMEO` 2 s,
/// rigctld_client.h:18 and rigctld.c:1430-1433, 1650-1656 at 814b01163).
@Suite(.serialized) struct RigControlServerSendTimeoutTests {

    @Test func defaultIsHamlibsTwoSeconds() {
        #expect(RigControlServer.clientSendTimeout == .seconds(2))
    }

    @Test func aClientThatStopsReadingIsClosedAndOthersAreServed() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let server = RigControlServer(rigController: rig)
        await server.setSessionSendTimeout(.milliseconds(300))
        let port = try await startOnFreePort(server)
        defer { Task { await server.stop() } }

        let stalled = try StalledClient(port: port)
        defer { stalled.close() }
        let healthy = try await TestClient.connect(port: port)
        defer { healthy.close() }
        #expect(try await healthy.request("F 14074000") == "RPRT 0\n")

        // About 2 MB of replies that nobody reads: far more than the two
        // socket buffers hold, so the server's writes stall.
        stalled.send(String(repeating: "\\get_modes\n", count: 1_000))

        // The healthy client is answered while the other one stalls.
        #expect(try await healthy.request("f", lines: 1) == "14074000\n")

        var count = await server.sessionCount
        for _ in 0..<100 where count > 1 {
            try await Task.sleep(for: .milliseconds(100))
            count = await server.sessionCount
        }
        #expect(count == 1, "the stalled connection is closed")
        #expect(try await healthy.request("F 7074000") == "RPRT 0\n")
    }
}

/// A blocking BSD-socket client with a small receive buffer that never reads.
private final class StalledClient: @unchecked Sendable {
    private let fd: Int32

    init(port: UInt16) throws {
        fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw RigError.notConnected }
        var size: Int32 = 1024
        setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &size, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else {
            Darwin.close(fd)
            throw RigError.notConnected
        }
    }

    func send(_ text: String) {
        let bytes = Array(text.utf8)
        var offset = 0
        while offset < bytes.count {
            let written = bytes[offset...].withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            guard written > 0 else { return }
            offset += written
        }
    }

    func close() { Darwin.close(fd) }
}
