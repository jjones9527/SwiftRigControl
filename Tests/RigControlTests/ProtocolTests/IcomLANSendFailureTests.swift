import Foundation
import Darwin
import Testing
@testable import RigControl

/// A CI-V command over Icom LAN fails at once when its send fails or the CI-V
/// socket has an error pending, as Hamlib's `icom_network_civ_send` does
/// (`network_session.c:2616-2620` at `ba5c3640c`). Until 2026-12-28 the
/// command waited out its reply timeout. Loopback UDP against the fake radio;
/// nothing here waits on the clock for the outcome. Not run against a radio.
@Suite(.serialized) struct IcomLANSendFailureTests {

    private static let fast = IcomLANTiming(
        handshakeAttempts: 6, handshakeTimeout: .milliseconds(150), idleInterval: .milliseconds(20),
        pingInterval: .milliseconds(60), tokenRenewal: .seconds(60), disconnectGrace: .milliseconds(20),
        civDrainQuiet: .milliseconds(30), civDrainTotal: .milliseconds(120), tick: .milliseconds(10),
        retransmitInterval: .milliseconds(40), minimumLiveness: .milliseconds(100),
        reconnectInitial: .milliseconds(80), reconnectMaximum: .milliseconds(320))

    private func open(_ radio: FakeIcomRadio) async throws -> IcomLANTransport {
        let configuration = try IcomLANConfiguration(
            host: "127.0.0.1", controlPort: radio.controlPort, username: "user", password: "secret",
            livenessTimeout: .seconds(30), autoReconnect: false)
        let lan = try IcomLANTransport(configuration: configuration, for: .Icom.ic9700(), timing: Self.fast)
        try await lan.open()
        return lan
    }

    /// `FE FE A2 E0 03 FD`: read the frequency.
    private static let readFrequency: [UInt8] = [0xFE, 0xFE, 0xA2, 0xE0, 0x03, 0xFD]

    /// A CI-V frame whose packet is larger than any UDP datagram, so the
    /// kernel refuses the send (`EMSGSIZE`) every time.
    private static let oversized: [UInt8] = [0xFE, 0xFE, 0xA2, 0xE0]
        + [UInt8](repeating: 0x00, count: Int(UInt16.max) - 5) + [0xFD]

    /// The send itself fails: the write throws the socket error, and the
    /// failure is noted against the CI-V socket at once.
    @Test func aFailedSendFailsTheCommandAtOnce() async throws {
        let radio = try FakeIcomRadio()
        radio.start()
        defer { radio.stop() }
        let lan = try await open(radio)
        do {
            try await lan.write(Data(Self.oversized))
            Issue.record("the write did not fail")
        } catch let error as RigError {
            #expect(error == .serialPortError("Icom LAN CI-V socket error: \(String(cString: strerror(EMSGSIZE))) (\(EMSGSIZE))"))
        }
        await lan.close()
    }

    /// An error already pending on the CI-V socket: the frame still goes out
    /// (kept for a retransmit request, as Hamlib's is), then the command
    /// fails with that error. Error and send run in one actor turn, so no
    /// packet from the fake radio can clear the error in between.
    @Test func aPendingSocketErrorFailsTheCommandAfterSendingIt() async throws {
        let radio = try FakeIcomRadio()
        radio.start()
        defer { radio.stop() }
        let lan = try await open(radio)
        let before = radio.log.civFrames.count
        do {
            try await lan.session.sendFrame(Self.readFrequency, afterNoting: [ECONNREFUSED])
            Issue.record("the send did not fail")
        } catch let error as RigError {
            #expect(error == .serialPortError(
                "Icom LAN CI-V socket error: \(String(cString: strerror(ECONNREFUSED))) (\(ECONNREFUSED))"))
        }
        let log = await radio.log(until: { $0.civFrames.count > before })
        #expect(log.civFrames.dropFirst(before).first == Self.readFrequency)
        await lan.close()
    }

    /// Only the first error since the last packet is kept (`network_session.c:431-448`).
    @Test func theFirstPendingErrorIsReported() async throws {
        let radio = try FakeIcomRadio()
        radio.start()
        defer { radio.stop() }
        let lan = try await open(radio)
        do {
            try await lan.session.sendFrame(Self.readFrequency, afterNoting: [ENETDOWN, EHOSTUNREACH])
            Issue.record("the send did not fail")
        } catch let error as RigError {
            #expect(error == .serialPortError(
                "Icom LAN CI-V socket error: \(String(cString: strerror(ENETDOWN))) (\(ENETDOWN))"))
        }
        await lan.close()
    }

    /// A stream that ended has no code to report.
    @Test func socketErrorWithoutACode() {
        #expect(IcomLANSession.civSocketError(nil) == .serialPortError("Icom LAN CI-V socket failed"))
        #expect(IcomLANSession.civSocketError(0) == .serialPortError("Icom LAN CI-V socket error: short send (0)"))
    }

    /// The next packet clears the error, and commands work again: the reply
    /// to a frequency read arrives as before.
    @Test func aPacketClearsTheErrorAndCommandsWorkAgain() async throws {
        let radio = try FakeIcomRadio()
        radio.start()
        defer { radio.stop() }
        let lan = try await open(radio)
        await #expect(throws: RigError.self) {
            try await lan.session.sendFrame(Self.readFrequency, afterNoting: [ECONNREFUSED])
        }
        // The fake keeps sending idles and pings; one of them clears it.
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while await lan.session.channels[.civ]?.failed == true, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await lan.session.channels[.civ]?.failureCode == nil)
        try await lan.flush()
        try await lan.write(Data(Self.readFrequency))
        var reply = try await lan.readUntil(terminator: 0xFD, timeout: 5)
        if Array(reply) == Self.readFrequency {   // the fake echoes commands
            reply = try await lan.readUntil(terminator: 0xFD, timeout: 5)
        }
        #expect(reply.count > 4 && reply[4] == 0x03)
        await lan.close()
    }
}

extension IcomLANSession {
    /// Notes `codes` against the CI-V socket, then sends `frame`, in one
    /// actor turn.
    func sendFrame(_ frame: [UInt8], afterNoting codes: [Int32]) throws {
        if let localID = channels[.civ]?.localID {
            for code in codes { receiveFailed(.civ, localID: localID, code: code) }
        }
        try sendFrame(frame)
    }
}
