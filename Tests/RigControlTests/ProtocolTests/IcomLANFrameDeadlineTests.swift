import Foundation
import Darwin
import Testing
@testable import RigControl

/// A CI-V read over the Icom LAN session does not time out while a datagram
/// the socket already received waits to be handled. On a loaded Mac the
/// reader task can stall past a read's whole timeout; timing out then left
/// the reply for the next command (the clock-before-buffer flaw fixed in
/// `IOKitSerialPort`). Hamlib waits with `select(2)`, which reports a packet
/// that arrived during a stall (`network_session.c:517-563` at `ba5c3640c`).
///
/// The session's reader is never started: the test plays it, so the stall
/// lasts exactly as long as the test wants and no wall-clock race decides
/// the outcome. Real loopback UDP.
@Suite struct IcomLANFrameDeadlineTests {
    private static let clientID: UInt32 = 0x1111_2222
    private static let radioID: UInt32 = 0x3333_4444
    private static let reply: [UInt8] = [0xfe, 0xfe, 0xe0, 0xa2, 0x03, 0x00, 0x00, 0x14, 0x45, 0x00, 0xfd]

    private struct Stage {
        let session: IcomLANSession
        let socket: IcomLANSocket
        let radio: Int32

        /// Sends `packet` from the radio and waits until the socket's reader
        /// thread has received it, unhandled.
        func deliver(_ packet: [UInt8]) async throws {
            let before = socket.unhandledPackets
            var target = IcomLANFrameDeadlineTests.loopback(socket.localPort)
            var datagram = packet
            _ = withUnsafePointer(to: &target) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(radio, &datagram, datagram.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            try await IcomLANFrameDeadlineTests.waitFor { socket.unhandledPackets > before }
        }

        /// Hands the next received datagram to the session, as its reader would.
        func handleNext() async throws {
            var events = socket.events.makeAsyncIterator()
            let event = try #require(await events.next())
            await session.handle(event, on: .civ, socket: socket, localID: IcomLANFrameDeadlineTests.clientID)
        }

        func close() {
            socket.close()
            Darwin.close(radio)
        }
    }

    static func loopback(_ port: UInt16) -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        return address
    }

    static func waitFor(_ condition: () async -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while await !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await condition())
    }

    /// A connected session whose CI-V channel is a real socket to a bound
    /// loopback "radio", with no reader running.
    private func stage() async throws -> Stage {
        let radio = socket(AF_INET, SOCK_DGRAM, 0)
        try #require(radio >= 0)
        var local = Self.loopback(0)
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &local) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(radio, $0, size) }
        }
        try #require(bound == 0)
        var length = size
        _ = withUnsafeMutablePointer(to: &local) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(radio, $0, &length) }
        }
        let socket = try await IcomLANSocket.open(
            role: .civ, host: "127.0.0.1", port: UInt16(bigEndian: local.sin_port))
        let session = IcomLANSession(
            configuration: try IcomLANConfiguration(host: "127.0.0.1", username: "user", password: "secret"),
            expectedRadioName: "IC-9700", configuredCIVAddress: 0xa2)
        await session.installCIVChannelForTesting(socket, localID: Self.clientID)
        return Stage(session: session, socket: socket, radio: radio)
    }

    private func civPacket(sequence: UInt16) throws -> [UInt8] {
        try IcomLANPacket.civ(
            frame: Self.reply, reply: 0xc0, sendSequence: sequence, sequence: sequence,
            localID: Self.radioID, remoteID: Self.clientID)
    }

    /// The reply arrived before the deadline but its handling was stalled
    /// past it: the read waits for it and returns it.
    @Test func aReplyReceivedButUnhandledAtTheDeadlineIsReturned() async throws {
        let stage = try await stage()
        defer { stage.close() }
        try await stage.deliver(try civPacket(sequence: 1))

        let read = Task { await stage.session.nextFrame(timeout: .milliseconds(20)) }
        try await Self.waitFor { await stage.session.overdueFrameWaiter?.packetsLeft == 1 }
        try await stage.handleNext()

        #expect(await read.value == Self.reply)
        #expect(stage.socket.unhandledPackets == 0)
        #expect(await stage.session.overdueFrameWaiter == nil)
    }

    /// The wait is bounded by what had arrived at the deadline: once those
    /// packets are handled without a frame, the read times out.
    @Test func theWaitEndsWhenThePacketsReceivedByTheDeadlineAreHandled() async throws {
        let stage = try await stage()
        defer { stage.close() }
        try await stage.deliver(IcomLANPacket.control(
            .idle, sequence: 1, localID: Self.radioID, remoteID: Self.clientID))

        let read = Task { await stage.session.nextFrame(timeout: .milliseconds(20)) }
        try await Self.waitFor { await stage.session.overdueFrameWaiter?.packetsLeft == 1 }
        try await stage.handleNext()

        #expect(await read.value == nil)
        #expect(await stage.session.overdueFrameWaiter == nil)
    }

    /// Nothing received: the read times out at its deadline.
    @Test func nothingReceivedTimesOutAtTheDeadline() async throws {
        let stage = try await stage()
        defer { stage.close() }
        #expect(await stage.session.nextFrame(timeout: .milliseconds(20)) == nil)
        #expect(await stage.session.overdueFrameWaiter == nil)
    }
}

extension IcomLANSession {
    /// Makes the session connected with `socket` as its CI-V channel, without
    /// a handshake or a reader.
    func installCIVChannelForTesting(_ socket: IcomLANSocket, localID: UInt32) {
        channels[.civ] = Channel(socket: socket, localID: localID, lastHeard: .now)
        state = .connected
    }
}
