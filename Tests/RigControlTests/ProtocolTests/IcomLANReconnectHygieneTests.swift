import Darwin
import Foundation
import Testing
@testable import RigControl

/// Bench row 6.4 (2026-12-25): after a cable pull, an IC-9700 with
/// `autoReconnect` never came back in the same process, although a fresh
/// process connected at once. These tests pin down that a failed handshake
/// attempt leaves nothing behind (no socket to the radio, no task) and that
/// a later attempt in the same process succeeds, whichever step failed.
@Suite(.serialized) struct IcomLANReconnectHygieneTests {
    private static let fast = IcomLANTiming(
        handshakeAttempts: 4, handshakeTimeout: .milliseconds(100), idleInterval: .milliseconds(20),
        pingInterval: .milliseconds(60), tokenRenewal: .seconds(60), disconnectGrace: .milliseconds(20),
        civDrainQuiet: .milliseconds(30), civDrainTotal: .milliseconds(120), tick: .milliseconds(10),
        retransmitInterval: .milliseconds(40), minimumLiveness: .milliseconds(100),
        reconnectInitial: .milliseconds(80), reconnectMaximum: .milliseconds(320))

    private let readFrequency: [UInt8] = [0xfe, 0xfe, 0xa2, 0xe0, 0x03, 0xfd]

    private func transport(to radio: FakeIcomRadio, autoReconnect: Bool) throws -> IcomLANTransport {
        let configuration = try IcomLANConfiguration(
            host: "127.0.0.1", controlPort: radio.controlPort, username: "user", password: "secret",
            livenessTimeout: .milliseconds(300), autoReconnect: autoReconnect)
        return try IcomLANTransport(configuration: configuration, for: .Icom.ic9700(), timing: Self.fast)
    }

    private func eventually(_ seconds: Double = 5, _ condition: () async -> Bool) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        while ContinuousClock.now < deadline {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return await condition()
    }

    /// Open sockets of this process whose peer is one of the fake radio's
    /// ports. Other suites' sockets never match: each radio has its own ports.
    static func socketsConnected(to radio: FakeIcomRadio) -> Int {
        let ports: Set<UInt16> = [radio.controlPort, radio.civPort, radio.audioPort]
        var count = 0
        for descriptor in 0..<getdtablesize() {
            var info = stat()
            guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFSOCK else { continue }
            var peer = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let named = withUnsafeMutablePointer(to: &peer) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getpeername(descriptor, $0, &length) }
            }
            guard named == 0, peer.sin_family == sa_family_t(AF_INET) else { continue }
            if ports.contains(UInt16(bigEndian: peer.sin_port)) { count += 1 }
        }
        return count
    }

    private func readReply(_ lan: IcomLANTransport) async throws -> [UInt8] {
        try await lan.write(Data(readFrequency))
        return Array(try await lan.readUntil(terminator: 0xfd, timeout: 2))
    }

    @Test func socketsToTheRadioAreCountedWhileConnected() async throws {
        let radio = try FakeIcomRadio()
        radio.start()
        defer { radio.stop() }
        let lan = try transport(to: radio, autoReconnect: false)
        try await lan.open()
        // Control, CI-V and audio.
        #expect(Self.socketsConnected(to: radio) == 3)
        await lan.close()
        #expect(await eventually(2) { Self.socketsConnected(to: radio) == 0 })
    }

    /// The radio up but silent (the bench's `handshakeTimeout(step: "probe")`
    /// once the cable was back): the failed connect closes its socket, and
    /// a connect in the same process works once the radio answers.
    @Test func aConnectThatTimedOutAtTheProbeLeavesNothingBehind() async throws {
        let radio = try FakeIcomRadio()
        radio.start()
        defer { radio.stop() }
        radio.silent = true
        let lan = try transport(to: radio, autoReconnect: false)
        await #expect(throws: IcomLANError.handshakeTimeout(step: "probe")) { try await lan.open() }
        #expect(await eventually(2) { Self.socketsConnected(to: radio) == 0 })
        #expect(await lan.session.keepalive == nil)
        #expect(await lan.session.channels.isEmpty)

        radio.silent = false
        try await lan.open()
        _ = try await readReply(lan)
        await lan.close()
    }

    /// The bench sequence in miniature: the session is lost, attempts fail
    /// at the probe while the radio is silent, then the radio answers and
    /// the background reconnect brings the session back, with exactly one
    /// set of sockets open.
    @Test func reconnectRecoversAfterProbeTimeouts() async throws {
        let radio = try FakeIcomRadio()
        radio.start()
        defer { radio.stop() }
        let lan = try transport(to: radio, autoReconnect: true)
        try await lan.open()

        radio.silent = true
        #expect(await eventually { await lan.lossReason == .linkTimeout })
        // At least two attempts fail at the probe, as on the bench.
        #expect(await eventually(10) {
            await lan.reconnectAttempts.filter { $0.failure?.contains("probe") == true }.count >= 2
        })
        // Between attempts nothing is left open toward the radio. The next
        // attempt may already be under way, so allow its control socket.
        #expect(Self.socketsConnected(to: radio) <= 1)

        radio.silent = false
        #expect(await eventually(10) { await lan.lossReason == nil })
        _ = try await readReply(lan)
        #expect(Self.socketsConnected(to: radio) == 3)
        await lan.close()
        #expect(await eventually(2) { Self.socketsConnected(to: radio) == 0 })
    }
}
