import Darwin
import Foundation
import Network
import Testing
@testable import RigControl

/// Locks the optional listen address, the counterpart of Hamlib
/// `rigctld -T` (`tests/rigctld.c:628`, `:965` at 75706af): bound to
/// loopback, only this Mac can connect; with no address, the server keeps
/// listening on every interface as before.
@Suite(.serialized) struct RigControlServerListenAddressTests {

    @Test func defaultListensOnEveryInterface() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        let server = RigControlServer(rigController: rig)
        #expect(server.listenAddress == nil)
        #expect(RigControlServer.loopbackAddress == "127.0.0.1")
    }

    @Test func loopbackServerAnswersOnLoopback() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let server = RigControlServer(rigController: rig, listenAddress: RigControlServer.loopbackAddress)
        let port = try await startOnFreePort(server)
        defer { Task { await server.stop() } }

        let client = try await TestClient.connect(port: port)
        defer { client.close() }
        #expect(try await client.request("T 0").contains("RPRT 0"))
    }

    @Test func ipv6LoopbackServerAnswersOnIPv6Loopback() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let server = RigControlServer(rigController: rig, listenAddress: "::1")
        let port = try await startOnFreePort(server)
        defer { Task { await server.stop() } }

        let client = try await TestClient.connect(host: "::1", port: port)
        defer { client.close() }
        #expect(try await client.request("T 0").contains("RPRT 0"))
    }

    /// The point of the option: another interface of this Mac stands in for
    /// a remote host, and is refused. Skipped on a machine with no
    /// non-loopback IPv4 address.
    @Test func loopbackServerRefusesOtherInterfaces() async throws {
        guard let lanAddress = Self.nonLoopbackIPv4Address() else { return }
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let server = RigControlServer(rigController: rig, listenAddress: RigControlServer.loopbackAddress)
        let port = try await startOnFreePort(server)
        defer { Task { await server.stop() } }

        await #expect(throws: (any Error).self) {
            let client = try await TestClient.connect(host: NWEndpoint.Host(lanAddress), port: port)
            client.close()
        }
    }

    /// The default is unchanged: the same interface is accepted when no
    /// address is given.
    @Test func defaultServerAnswersOnOtherInterfaces() async throws {
        guard let lanAddress = Self.nonLoopbackIPv4Address() else { return }
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let server = RigControlServer(rigController: rig)
        let port = try await startOnFreePort(server)
        defer { Task { await server.stop() } }

        let client = try await TestClient.connect(host: NWEndpoint.Host(lanAddress), port: port)
        defer { client.close() }
        #expect(try await client.request("T 0").contains("RPRT 0"))
    }

    /// Host names are refused rather than resolved, so the exposed
    /// interface is never a surprise; so is an address this Mac does not
    /// have (192.0.2.1 is TEST-NET-1, RFC 5737).
    @Test(arguments: ["localhost", "not an address", "192.0.2.1"])
    func unusableAddressFailsToStart(_ address: String) async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        let server = RigControlServer(rigController: rig, listenAddress: address)
        let port = UInt16.random(in: 40_000...60_000)
        await #expect(throws: RigControlServerError.self) {
            try await server.start(port: port)
        }
        #expect(await !server.isRunning)
        #expect(await server.port == nil)
    }

    /// First IPv4 address of an up, non-loopback interface, if any.
    private static func nonLoopbackIPv4Address() -> String? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return nil }
        defer { freeifaddrs(head) }
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(entry.pointee.ifa_flags)
            guard let addr = entry.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            return String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        }
        return nil
    }
}
