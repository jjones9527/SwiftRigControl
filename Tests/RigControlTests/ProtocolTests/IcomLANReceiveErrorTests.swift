import Foundation
import Darwin
import Testing
@testable import RigControl

/// A hard receive error does not end an Icom LAN socket's stream, as it does
/// not end Hamlib's receive loop (`icom_network_session_recv_timeout`,
/// `network_session.c:517-563` at `ba5c3640c`): the error is noted, the next
/// packet clears it (`:1009`), and only silence for the liveness timeout loses
/// the session (`check_health`, `:1057`). Real loopback UDP; the ICMP
/// port-unreachable stands in for the radio vanishing (the cable-pull case
/// benched on 2026-12-25). Nothing here has been run against a radio.
@Suite(.serialized) struct IcomLANReceiveErrorTests {

    private static func address(_ port: UInt16) -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        return address
    }

    /// A UDP socket bound to `127.0.0.1:port` (0 for any free port).
    private func bound(port: UInt16 = 0) throws -> (Int32, UInt16) {
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let descriptor = socket(AF_INET, SOCK_DGRAM, 0)
        try #require(descriptor >= 0)
        var enabled: Int32 = 1
        _ = setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &enabled, socklen_t(MemoryLayout<Int32>.size))
        var local = Self.address(port)
        let result = withUnsafePointer(to: &local) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, size) }
        }
        try #require(result == 0)
        var length = size
        _ = withUnsafeMutablePointer(to: &local) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }
        return (descriptor, UInt16(bigEndian: local.sin_port))
    }

    private func send(_ bytes: [UInt8], from descriptor: Int32, to port: UInt16) {
        var target = Self.address(port)
        var datagram = bytes
        _ = withUnsafePointer(to: &target) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(descriptor, &datagram, datagram.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
    }

    /// Collects `socket`'s events until `stop` says so or `seconds` pass.
    /// Send errors are skipped: the kernel may report the refusal on the
    /// test's own pokes instead of the receive, and these tests are about
    /// the receive.
    private func events(
        _ socket: IcomLANSocket, seconds: Double = 10, until stop: @escaping @Sendable ([IcomLANSocket.Event]) -> Bool
    ) async -> [IcomLANSocket.Event] {
        await withTaskGroup(of: [IcomLANSocket.Event]?.self) { group in
            group.addTask {
                var seen: [IcomLANSocket.Event] = []
                for await event in socket.events where !event.isSendError {
                    seen.append(event)
                    if stop(seen) { break }
                }
                return seen
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(seconds))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? []
        }
    }

    // MARK: Socket

    /// The radio's port goes away (ICMP port unreachable: `ECONNREFUSED` on
    /// the connected socket), then comes back: the error is reported once and
    /// the stream goes on to deliver the next datagram. Through v1.6.0 the
    /// first error finished the stream.
    @Test func aRefusedPortIsReportedOnceAndReceivingGoesOn() async throws {
        var radio = try bound()
        let port = radio.1
        let socket = try await IcomLANSocket.open(role: .civ, host: "127.0.0.1", port: port)
        defer { socket.close() }

        Darwin.close(radio.0)
        for index in 0..<3 {
            socket.send([UInt8(index)])
            try await Task.sleep(for: .milliseconds(30))
        }
        // The radio is back on the same port and sends.
        radio = try bound(port: port)
        defer { Darwin.close(radio.0) }
        let sender = radio.0, clientPort = socket.localPort
        let feeder = Task {
            for _ in 0..<500 where !Task.isCancelled {   // until cancelled, up to 10 s
                send([0xaa, 0x55], from: sender, to: clientPort)
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
        defer { feeder.cancel() }

        let seen = await events(socket) { $0.contains(.packet([0xaa, 0x55])) }
        #expect(seen.first == .receiveError(ECONNREFUSED))
        #expect(seen.filter { if case .receiveError = $0 { true } else { false } }.count == 1)
        #expect(seen.last == .packet([0xaa, 0x55]))
    }

    /// A new error after a packet is reported again. Each step waits for the
    /// event before the next one starts (fixed 60 ms sleeps lost the order
    /// under a load average near 130, 2026-12-28), and datagrams are resent
    /// until their effect shows, in case the kernel rate-limits ICMP.
    @Test func anErrorAfterAPacketIsReportedAgain() async throws {
        let radio = try bound()
        let port = radio.1
        let socket = try await IcomLANSocket.open(role: .civ, host: "127.0.0.1", port: port)
        defer { socket.close() }
        Darwin.close(radio.0)
        let clientPort = socket.localPort
        let rebound = Self.bindSocket(port: port)
        let seen = await withTaskGroup(of: [IcomLANSocket.Event]?.self) { group in
            group.addTask {
                var seen: [IcomLANSocket.Event] = []
                var events = socket.events.filter { !$0.isSendError }.makeAsyncIterator()
                func repeating(_ body: @escaping @Sendable () -> Void) -> Task<Void, Never> {
                    Task { while !Task.isCancelled { body(); try? await Task.sleep(for: .milliseconds(50)) } }
                }
                // 1. The closed port refuses: the error is reported once.
                let poke = repeating { socket.send([1]) }
                guard let first = await events.next() else { return seen }
                poke.cancel()
                seen.append(first)
                // 2. A packet arrives from the rebound port and clears it.
                guard let again = rebound() else { return seen }
                let feed = repeating { Self.sendDatagram([7], from: again, to: clientPort) }
                guard let packet = await events.next() else { return seen }
                feed.cancel()
                seen.append(packet)
                // 3. Closed again: the next error is reported again (packets
                //    still in flight from step 2 may come first).
                Darwin.close(again)
                let poke2 = repeating { socket.send([2]) }
                defer { poke2.cancel() }
                while let event = await events.next() {
                    if case .receiveError = event { seen.append(event); break }
                }
                return seen
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(20))
                return nil
            }
            let result = await group.next() ?? nil
            group.cancelAll()
            return result ?? []
        }
        #expect(seen == [.receiveError(ECONNREFUSED), .packet([7]), .receiveError(ECONNREFUSED)])
    }

    /// Binds a UDP socket to `port` on 127.0.0.1 when called; nil on failure.
    private static func bindSocket(port: UInt16) -> @Sendable () -> Int32? {
        {
            let descriptor = socket(AF_INET, SOCK_DGRAM, 0)
            guard descriptor >= 0 else { return nil }
            var enabled: Int32 = 1
            _ = setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &enabled, socklen_t(MemoryLayout<Int32>.size))
            var local = Self.address(port)
            let result = withUnsafePointer(to: &local) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            if result != 0 { Darwin.close(descriptor); return nil }
            return descriptor
        }
    }

    private static func sendDatagram(_ bytes: [UInt8], from descriptor: Int32, to port: UInt16) {
        var target = Self.address(port)
        var datagram = bytes
        _ = withUnsafePointer(to: &target) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(descriptor, &datagram, datagram.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
    }

    @Test func errorClassesFollowHamlib() {
        for code in [EAGAIN, EWOULDBLOCK, EINTR, ENOBUFS] { #expect(IcomLANDescriptor.isTransient(code)) }
        for code in [ECONNREFUSED, ENETDOWN, EHOSTUNREACH, ENETUNREACH, EHOSTDOWN] {
            #expect(!IcomLANDescriptor.isTransient(code))
            #expect(!IcomLANDescriptor.isUnusableDescriptor(code))
        }
        #expect(IcomLANDescriptor.receiveErrorPause == 10_000)  // ICOM_NETWORK_SESSION_RECV_ERROR_PAUSE_MS
    }

    // MARK: Session

    private static let fast = IcomLANTiming(
        handshakeAttempts: 6, handshakeTimeout: .milliseconds(150), idleInterval: .milliseconds(20),
        pingInterval: .milliseconds(60), tokenRenewal: .seconds(60), disconnectGrace: .milliseconds(20),
        civDrainQuiet: .milliseconds(30), civDrainTotal: .milliseconds(120), tick: .milliseconds(10),
        retransmitInterval: .milliseconds(40), minimumLiveness: .milliseconds(100),
        reconnectInitial: .milliseconds(80), reconnectMaximum: .milliseconds(320))

    private func open(_ radio: FakeIcomRadio, liveness: Duration) async throws -> IcomLANTransport {
        let configuration = try IcomLANConfiguration(
            host: "127.0.0.1", controlPort: radio.controlPort, username: "user", password: "secret",
            livenessTimeout: liveness, autoReconnect: false)
        let lan = try IcomLANTransport(configuration: configuration, for: .Icom.ic9700(), timing: Self.fast)
        try await lan.open()
        return lan
    }

    private func eventually(_ seconds: Double = 10, _ condition: () async -> Bool) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        while ContinuousClock.now < deadline {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return await condition()
    }

    /// A receive error followed by traffic is a hiccup: the next packet clears
    /// it and the session is not lost however long it runs.
    @Test func anErrorFollowedByTrafficDoesNotLoseTheSession() async throws {
        let radio = try FakeIcomRadio()
        radio.start()
        defer { radio.stop() }
        let lan = try await open(radio, liveness: .milliseconds(300))
        let civ = try #require(await lan.session.channels[.civ]?.localID)

        await lan.session.receiveFailed(.civ, localID: civ)
        #expect(await lan.session.channels[.civ]?.failed == true)
        #expect(await eventually { await lan.session.channels[.civ]?.failed == false })
        try await Task.sleep(for: .milliseconds(500))
        #expect(await lan.lossReason == nil)
        await lan.close()
    }

    /// The radio vanishes: silence with a receive error pending is reported
    /// as a socket error, not a plain link timeout.
    ///
    /// The error is injected rather than waited for: whether the kernel
    /// delivers an ICMP port-unreachable in time depends on its rate limit
    /// (the real `ECONNREFUSED` path is covered by the socket tests above).
    /// A vanished radio draws errors on every socket the client sends on, so
    /// the error goes on both: liveness judges only the sockets that have gone
    /// silent (`network_session.c:1077-1092` at `ba5c3640c`), and the control
    /// socket, last heard a moment before CI-V, is often silent alone in the
    /// first sweep. With the error on CI-V only this reported `.linkTimeout`
    /// in 10 of 40 runs on a loaded Mac. The error is re-noted until the loss
    /// so a packet the client had not yet processed when the radio fell
    /// silent cannot clear it (any packet clears it, `:1009`).
    @Test func silenceWithReceiveErrorsIsASocketError() async throws {
        let radio = try FakeIcomRadio()
        radio.start()
        defer { radio.stop() }
        let lan = try await open(radio, liveness: .milliseconds(300))
        let control = try #require(await lan.session.channels[.control]?.localID)
        let civ = try #require(await lan.session.channels[.civ]?.localID)
        radio.silent = true
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while await lan.lossReason == nil, ContinuousClock.now < deadline {
            await lan.session.receiveFailed(.control, localID: control)
            await lan.session.receiveFailed(.civ, localID: civ)
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await lan.lossReason == .socketError)
        await lan.close()
    }

    // MARK: Send errors

    /// A datagram larger than UDP allows (`EMSGSIZE`) stands in for a send
    /// the kernel refuses; Hamlib's `send_raw` notes such a failure against
    /// the socket (`network_session.c:452-469` at `ba5c3640c`).
    private static let oversized = [UInt8](repeating: 0, count: 70_000)

    /// A refused send is reported on the socket's event stream. Before
    /// wave 7 it was dropped.
    @Test func aRefusedSendIsReportedAsASendError() async throws {
        let radio = try bound()
        defer { Darwin.close(radio.0) }
        let socket = try await IcomLANSocket.open(role: .civ, host: "127.0.0.1", port: radio.1)
        defer { socket.close() }
        socket.send(Self.oversized)
        let seen = await withTaskGroup(of: IcomLANSocket.Event?.self) { group in
            group.addTask {
                for await event in socket.events where event.isSendError { return event }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(10))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        #expect(seen == .sendError(EMSGSIZE))
    }

    /// Silence after refused sends is a socket error, as silence after
    /// receive errors is (the test above), with the failure coming from real
    /// sends rather than an injected note. Re-sent until the loss for the
    /// same reason the receive errors are re-noted there.
    @Test func silenceWithSendErrorsIsASocketError() async throws {
        let radio = try FakeIcomRadio()
        radio.start()
        defer { radio.stop() }
        let lan = try await open(radio, liveness: .milliseconds(300))
        let control = try #require(await lan.session.channels[.control]?.socket)
        let civ = try #require(await lan.session.channels[.civ]?.socket)
        radio.silent = true
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while await lan.lossReason == nil, ContinuousClock.now < deadline {
            control.send(Self.oversized)
            civ.send(Self.oversized)
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await lan.lossReason == .socketError)
        await lan.close()
    }
}

extension IcomLANSocket.Event {
    var isSendError: Bool {
        if case .sendError = self { true } else { false }
    }
}
