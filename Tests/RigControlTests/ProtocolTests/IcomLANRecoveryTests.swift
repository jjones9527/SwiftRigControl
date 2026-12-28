import Foundation
import Testing
@testable import RigControl

/// Loss, duplicate, reorder, restart, liveness and reconnect behaviour of the
/// Icom LAN session, against `FakeIcomRadio`. Real loopback UDP with shortened
/// timings (the sockets are real, so a virtual clock would not reach them);
/// the pure sequencing rules are covered with injected time in
/// `IcomLANSequencingTests`. Nothing here has been run against a radio.
@Suite(.serialized) struct IcomLANRecoveryTests {
    private static let fast = IcomLANTiming(
        handshakeAttempts: 6, handshakeTimeout: .milliseconds(150), idleInterval: .milliseconds(20),
        pingInterval: .milliseconds(60), tokenRenewal: .seconds(60), disconnectGrace: .milliseconds(20),
        civDrainQuiet: .milliseconds(30), civDrainTotal: .milliseconds(120), tick: .milliseconds(10),
        retransmitInterval: .milliseconds(40), minimumLiveness: .milliseconds(100),
        reconnectInitial: .milliseconds(80), reconnectMaximum: .milliseconds(320))

    private let readFrequency: [UInt8] = [0xfe, 0xfe, 0xa2, 0xe0, 0x03, 0xfd]

    private func makeRadio(_ configure: (FakeIcomRadio) -> Void = { _ in }) throws -> FakeIcomRadio {
        let radio = try FakeIcomRadio()
        configure(radio)
        radio.start()
        return radio
    }

    private func transport(
        to radio: FakeIcomRadio, liveness: Duration? = .seconds(5), autoReconnect: Bool = false,
        unkeyAnswerWindow: Duration = .seconds(10), handshakeTimeout: Duration? = nil
    ) throws -> IcomLANTransport {
        let configuration = try IcomLANConfiguration(
            host: "127.0.0.1", controlPort: radio.controlPort, username: "user", password: "secret",
            livenessTimeout: liveness, autoReconnect: autoReconnect)
        var timing = Self.fast
        // Wide by default, so a loaded runner cannot lapse the claim in the
        // tests that rely on it; the expiry test narrows it.
        timing.unkeyAnswerWindow = unkeyAnswerWindow
        // Widened by tests that count logins: a fake radio slower than
        // 150 ms on a loaded runner draws a resend, as it should.
        if let handshakeTimeout { timing.handshakeTimeout = handshakeTimeout }
        return try IcomLANTransport(configuration: configuration, for: .Icom.ic9700(), timing: timing)
    }

    /// Reads the frequency and returns the reply's BCD digits.
    private func readReply(_ lan: IcomLANTransport, timeout: TimeInterval = 2) async throws -> [UInt8] {
        try await lan.write(Data(readFrequency))
        return Array(try await lan.readUntil(terminator: 0xfd, timeout: timeout))
    }

    /// Polls until `condition` holds, or fails after `seconds`.
    private func eventually(_ seconds: Double = 10, _ condition: () async -> Bool) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        while ContinuousClock.now < deadline {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return await condition()
    }

    // MARK: Packet loss and ordering

    @Test func aLostReplyIsAskedForAgainAndDelivered() async throws {
        let radio = try makeRadio { $0.echoesCommands = false; $0.frequencyHz = 144_300_000 }
        defer { radio.stop() }
        let lan = try transport(to: radio)
        try await lan.open()

        radio.dropNextFrames = 1
        let reply = try await readReply(lan)
        // 144.300 MHz as little-endian BCD.
        #expect(Array(reply[5..<10]) == [0x00, 0x00, 0x30, 0x44, 0x01])
        let asked = radio.log.civRetransmitRequests.flatMap { $0 }
        #expect(!asked.isEmpty)
        await lan.close()
    }

    @Test func aDuplicatedReplyIsDeliveredOnce() async throws {
        let radio = try makeRadio { $0.echoesCommands = false }
        defer { radio.stop() }
        let lan = try transport(to: radio)
        try await lan.open()

        radio.duplicateFrames = true
        _ = try await readReply(lan)
        // The copy must not be taken as the answer to the next command.
        await #expect(throws: RigError.timeout) { _ = try await lan.readUntil(terminator: 0xfd, timeout: 0.3) }
        let duplicates = await lan.session.statistics[.civ]?.duplicates ?? 0
        #expect(duplicates >= 1)
        await lan.close()
    }

    @Test func aReorderedReplyIsDeliveredOnce() async throws {
        let radio = try makeRadio { $0.echoesCommands = false }
        defer { radio.stop() }
        let lan = try transport(to: radio)
        try await lan.open()

        radio.reorderNextFrame = true
        let reply = try await readReply(lan)
        #expect(reply.first == 0xfe)
        await #expect(throws: RigError.timeout) { _ = try await lan.readUntil(terminator: 0xfd, timeout: 0.3) }
        await lan.close()
    }

    @Test func theRadioCanAskForOurCommandAgain() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio)
        try await lan.open()
        _ = try await readReply(lan)

        let sent = radio.log.civPackets.filter { $0.count > 0x15 && $0.le16(0x04) == 0 }
        let command = try #require(sent.last { $0.last == 0xfd })
        let before = radio.log.civPackets.filter { $0 == command }.count
        radio.requestClientRetransmit([command.le16(0x06)])
        #expect(await eventually { radio.log.civPackets.filter { $0 == command }.count == before + 1 })
        await lan.close()
    }

    /// Pre-v1.5.0 review I3: one request naming huge ranges is answered with
    /// at most one replay window of packets, not one per sequence named.
    @Test func aHugeRetransmitRequestIsCapped() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio)
        try await lan.open()
        _ = try await readReply(lan)

        let latest = try #require(radio.log.civPackets.last).le16(0x06)
        let before = radio.log.civPackets.count
        // Four copies of a range ending ~30,000 sequences back: uncapped,
        // about 120,000 idles.
        radio.requestClientRetransmit(ranges: Array(repeating: (latest &- 30_000, latest &- 1), count: 4))
        try await Task.sleep(for: .milliseconds(400))
        let answered = radio.log.civPackets.count - before
        // 256 idles plus the session's own idles and pings in 400 ms.
        #expect(answered >= IcomLAN.sequenceWindow)
        #expect(answered < IcomLAN.sequenceWindow + 100)
        _ = try await readReply(lan)
        await lan.close()
    }

    @Test func aRestartedSequenceIsResynchronised() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio)
        try await lan.open()
        _ = try await readReply(lan)

        // Far ahead: more than can be recovered, so tracking starts over.
        radio.shiftCIVSequence(by: 1000)
        #expect(await eventually { await lan.session.statistics[.civ]?.resyncs ?? 0 >= 1 })
        _ = try await readReply(lan)

        // Far behind: a radio that began counting again.
        radio.shiftCIVSequence(by: -400)
        #expect(await eventually { await lan.session.statistics[.civ]?.resyncs ?? 0 >= 2 })
        _ = try await readReply(lan)
        await lan.close()
    }

    // MARK: Liveness

    /// Long enough that a loaded runner's scheduling gaps do not end the
    /// session before the fake radio is silenced (300 ms did, under a
    /// load average near 170, 2026-12-28); the waits below allow 10 s.
    private static let liveness: Duration = .seconds(1)

    @Test func silenceIsReportedButKeepsTimingOutWithoutAutoReconnect() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio, liveness: Self.liveness)
        try await lan.open()
        #expect(await lan.lossReason == nil)

        radio.silent = true
        #expect(await eventually { await lan.lossReason == .linkTimeout })
        // As in Hamlib, a quiet link is not failed fast: the call times out.
        try await lan.write(Data(readFrequency))
        await #expect(throws: RigError.timeout) { _ = try await lan.readUntil(terminator: 0xfd, timeout: 0.2) }

        // The radio comes back: the flag clears and control carries on.
        radio.silent = false
        #expect(await eventually { await lan.lossReason == nil })
        _ = try await readReply(lan)
        await lan.close()
    }

    @Test func aLivenessTimeoutOfNilNeverGivesUp() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio, liveness: nil)
        try await lan.open()
        radio.silent = true
        try await Task.sleep(for: .milliseconds(500))
        #expect(await lan.lossReason == nil)
        radio.silent = false
        await lan.close()
    }

    // MARK: Reconnect

    @Test func aDisconnectedSessionIsReestablishedInTheBackground() async throws {
        let radio = try makeRadio { $0.frequencyHz = 144_250_000 }
        defer { radio.stop() }
        let lan = try transport(to: radio, autoReconnect: true, handshakeTimeout: .seconds(5))
        try await lan.open()
        _ = try await readReply(lan)

        radio.disconnectClient()
        #expect(await eventually { await lan.lossReason == .peerDisconnected })
        // Calls fail at once while the session is down.
        await #expect(throws: IcomLANError.sessionLost(reason: .peerDisconnected)) {
            try await lan.write(Data(readFrequency))
        }

        #expect(await eventually { await lan.lossReason == nil })
        #expect(await lan.session.reconnectCount == 1)
        #expect(radio.log.logins == 2)
        let attempts = await lan.reconnectAttempts
        #expect(attempts.last?.failure == nil)
        #expect(attempts.count >= 1)
        let reply = try await readReply(lan)
        #expect(Array(reply[5..<10]) == [0x00, 0x00, 0x25, 0x44, 0x01])
        await lan.close()
    }

    @Test func silenceStartsAReconnectWhenItIsOn() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio, liveness: Self.liveness, autoReconnect: true)
        try await lan.open()

        radio.silent = true
        #expect(await eventually { await lan.lossReason == .linkTimeout })
        await #expect(throws: IcomLANError.sessionLost(reason: .linkTimeout)) {
            try await lan.write(Data(readFrequency))
        }
        radio.silent = false
        #expect(await eventually { await lan.lossReason == nil })
        _ = try await readReply(lan)
        await lan.close()
    }

    private static let key: [UInt8] = [0xfe, 0xfe, 0xa2, 0xe0, 0x1c, 0x00, 0x01, 0xfd]
    private static let unkey: [UInt8] = [0xfe, 0xfe, 0xa2, 0xe0, 0x1c, 0x00, 0x00, 0xfd]

    private func unkeysSent(_ radio: FakeIcomRadio) -> Int {
        radio.log.civPackets.filter { $0.count == 0x15 + Self.unkey.count && Array($0.suffix(8)) == Self.unkey }.count
    }

    /// Pre-v1.5.0 review I5: a link lost while keyed is unkeyed once, first
    /// thing after the reconnect, whether or not the application's own unkey
    /// was refused meanwhile; the reply does not shift later replies.
    @Test(arguments: [false, true])
    func aReconnectUnkeysARadioLeftKeyed(appTriedToUnkey: Bool) async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio, liveness: Self.liveness, autoReconnect: true)
        try await lan.open()
        try await lan.write(Data(Self.key))
        _ = try await lan.readUntil(terminator: 0xfd, timeout: 2)
        let unkeysBefore = unkeysSent(radio)

        radio.silent = true
        #expect(await eventually { await lan.lossReason == .linkTimeout })
        if appTriedToUnkey {
            await #expect(throws: IcomLANError.self) { try await lan.write(Data(Self.unkey)) }
        }
        radio.silent = false
        #expect(await eventually { await lan.lossReason == nil })

        #expect(await eventually { self.unkeysSent(radio) - unkeysBefore == 1 })
        #expect(await lan.session.unkeysAfterReconnect == 1)
        let reply = try await readReply(lan)
        #expect(reply[4] == 0x03)
        await lan.close()
    }

    /// The radio's answer to the reconnect unkey can take longer than the
    /// drain's quiet period. It used to outlast the drain and be read as the
    /// reply to the application's next command (seen as a one-in-60 flake of
    /// the test above). The reconnect now waits for that answer first.
    @Test func aSlowAnswerToTheReconnectUnkeyIsNotTakenAsTheNextReply() async throws {
        let unkey = Self.unkey
        let radio = try makeRadio {
            $0.responder = { frame, radio in
                // Longer than `civDrainQuiet` (30 ms), inside `handshakeTimeout` (150 ms).
                if frame == unkey { Thread.sleep(forTimeInterval: 0.08) }
                return radio.defaultResponse(to: frame)
            }
        }
        defer { radio.stop() }
        let lan = try transport(to: radio, liveness: Self.liveness, autoReconnect: true)
        try await lan.open()
        try await lan.write(Data(Self.key))
        _ = try await lan.readUntil(terminator: 0xfd, timeout: 2)

        radio.silent = true
        #expect(await eventually { await lan.lossReason == .linkTimeout })
        radio.silent = false
        #expect(await eventually { await lan.lossReason == nil })
        #expect(await lan.session.unkeysAfterReconnect == 1)

        let reply = try await readReply(lan)
        #expect(reply[4] == 0x03, "read \(reply.map { String(format: "%02X", $0) })")
        #expect(await lan.session.pendingUnkeyAnswer == nil)
        await lan.close()
    }

    /// An answer to the reconnect unkey that comes after the reconnect has
    /// finished is dropped, not read as the reply to the next command. The
    /// reconnect's wait is bounded (`handshakeTimeout`), and on a loaded CI
    /// runner the 80 ms answer above outlasted it (run 51191406566). Here the
    /// radio holds the answer until the next command arrives, so it always
    /// comes after the reconnect, whatever the load.
    @Test func anUnkeyAnswerHeldPastTheReconnectIsNotTakenAsTheNextReply() async throws {
        let unkey = Self.unkey
        var held: [[UInt8]] = []
        let radio = try makeRadio {
            $0.responder = { frame, radio in
                if frame == unkey {
                    held = radio.defaultResponse(to: frame)
                    return []
                }
                defer { held = [] }
                return held + radio.defaultResponse(to: frame)
            }
        }
        defer { radio.stop() }
        let lan = try transport(to: radio, liveness: Self.liveness, autoReconnect: true)
        try await lan.open()
        try await lan.write(Data(Self.key))
        _ = try await lan.readUntil(terminator: 0xfd, timeout: 2)

        radio.silent = true
        #expect(await eventually { await lan.lossReason == .linkTimeout })
        radio.silent = false
        #expect(await eventually { await lan.lossReason == nil })
        #expect(await lan.session.unkeysAfterReconnect == 1)
        #expect(await lan.session.pendingUnkeyAnswer != nil)

        let reply = try await readReply(lan)
        #expect(reply[4] == 0x03, "read \(reply.map { String(format: "%02X", $0) })")
        #expect(await lan.session.lateUnkeyAnswersDropped == 1)
        #expect(await lan.session.pendingUnkeyAnswer == nil)
        await lan.close()
    }

    /// A radio that never answers the reconnect unkey must not cost the
    /// application a later ACK: once `unkeyAnswerWindow` has passed, the
    /// claim lapses and the application's PTT ON gets its own ACK. The
    /// window (50 ms) is shorter than the reconnect's unanswered wait
    /// (`handshakeTimeout`, 150 ms), so it has always lapsed by the time the
    /// application can send, whatever the load.
    @Test func anUnansweredUnkeyDoesNotSwallowTheNextACKAfterTheWindow() async throws {
        let unkey = Self.unkey
        let radio = try makeRadio {
            $0.responder = { frame, radio in frame == unkey ? [] : radio.defaultResponse(to: frame) }
        }
        defer { radio.stop() }
        let lan = try transport(
            to: radio, liveness: Self.liveness, autoReconnect: true, unkeyAnswerWindow: .milliseconds(50))
        try await lan.open()
        try await lan.write(Data(Self.key))
        _ = try await lan.readUntil(terminator: 0xfd, timeout: 2)

        radio.silent = true
        #expect(await eventually { await lan.lossReason == .linkTimeout })
        radio.silent = false
        #expect(await eventually { await lan.lossReason == nil })
        #expect(await lan.session.unkeysAfterReconnect == 1)

        try await lan.write(Data(Self.key))
        let reply = Array(try await lan.readUntil(terminator: 0xfd, timeout: 2))
        #expect(reply == [0xfe, 0xfe, 0xe0, 0xa2, 0xfb, 0xfd])
        #expect(await lan.session.lateUnkeyAnswersDropped == 0)
        #expect(await lan.session.unkeyAnswerClaimsExpired == 1)
        #expect(await lan.session.pendingUnkeyAnswer == nil)
        await lan.close()
    }

    /// The claim's rule on its own, with the clock injected.
    @Test func anUnkeyAnswerClaimMatchesOnlyAnACKOrNAKToUsInsideItsWindow() {
        let start = ContinuousClock.now
        let pending = PendingUnkeyAnswer(radio: 0xa2, controller: 0xe0, expires: start + .seconds(1))
        #expect(pending.isAnswer([0xfe, 0xfe, 0xe0, 0xa2, 0xfb, 0xfd]))
        #expect(pending.isAnswer([0xfe, 0xfe, 0xe0, 0xa2, 0xfa, 0xfd]))
        #expect(!pending.isAnswer([0xfe, 0xfe, 0xe0, 0x94, 0xfb, 0xfd]))
        #expect(!pending.isAnswer([0xfe, 0xfe, 0xe0, 0xa2, 0x03, 0x00, 0x00, 0x30, 0x14, 0x01, 0xfd]))
        #expect(!pending.hasExpired(at: start + .milliseconds(999)))
        #expect(pending.hasExpired(at: start + .seconds(1)))
    }

    /// Unkeyed and acknowledged before the loss, with nothing refused while it
    /// was down: the reconnect sends nothing.
    @Test func aReconnectLeavesAnUnkeyedRadioAlone() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio, liveness: Self.liveness, autoReconnect: true)
        try await lan.open()
        try await lan.write(Data(Self.key))
        _ = try await lan.readUntil(terminator: 0xfd, timeout: 2)
        try await lan.write(Data(Self.unkey))
        _ = try await lan.readUntil(terminator: 0xfd, timeout: 2)
        let unkeysBefore = unkeysSent(radio)

        radio.silent = true
        #expect(await eventually { await lan.lossReason == .linkTimeout })
        radio.silent = false
        #expect(await eventually { await lan.lossReason == nil })
        _ = try await readReply(lan)
        #expect(unkeysSent(radio) == unkeysBefore)
        #expect(await lan.session.unkeysAfterReconnect == 0)
        await lan.close()
    }

    @Test func reconnectBacksOffWhileTheRadioRefuses() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio, autoReconnect: true)
        try await lan.open()

        radio.loginError = IcomLAN.loginErrorCredentials
        radio.disconnectClient()
        // Attempts at 80, 160, 320 ms ... each one logs in once.
        #expect(await eventually { radio.log.logins >= 4 })
        #expect(await lan.lossReason != nil)

        radio.loginError = 0
        #expect(await eventually { await lan.lossReason == nil })
        _ = try await readReply(lan)
        await lan.close()
    }

    @Test func closingWhileReconnectingStopsTheRetries() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio, autoReconnect: true)
        try await lan.open()

        radio.loginError = IcomLAN.loginErrorCredentials
        radio.disconnectClient()
        #expect(await eventually { radio.log.logins >= 2 })
        await lan.close()
        #expect(!(await lan.isOpen))
        let attempts = radio.log.logins
        try await Task.sleep(for: .milliseconds(500))
        #expect(radio.log.logins == attempts)
        #expect(await lan.session.state == .closed)
    }

    @Test func aTransportCanBeReopenedAfterClose() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio, handshakeTimeout: .seconds(5))
        try await lan.open()
        _ = try await readReply(lan)
        await lan.close()
        try await lan.open()
        _ = try await readReply(lan)
        await lan.close()
        #expect(radio.log.logins == 2)
    }
}
