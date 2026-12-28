import Foundation
import Testing
@testable import RigControl

/// The Icom LAN session against `FakeIcomRadio`, a simulator built from
/// Hamlib's `icom_network_mock.c` behaviour. Real UDP sockets on loopback;
/// nothing here has been run against a radio.
@Suite(.serialized) struct IcomLANSessionTests {
    /// Short timings so failure paths do not wait out the production values.
    private static let fast = IcomLANTiming(
        handshakeAttempts: 4, handshakeTimeout: .milliseconds(150), idleInterval: .milliseconds(20),
        pingInterval: .milliseconds(60), tokenRenewal: .seconds(60), disconnectGrace: .milliseconds(20),
        civDrainQuiet: .milliseconds(30), civDrainTotal: .milliseconds(120), tick: .milliseconds(10))

    private func makeRadio(_ configure: (FakeIcomRadio) -> Void = { _ in }) throws -> FakeIcomRadio {
        let radio = try FakeIcomRadio()
        configure(radio)
        radio.start()
        return radio
    }

    /// `handshakeTimeout` is widened by tests that count handshake packets:
    /// on a loaded runner the fake radio can take longer than 150 ms to
    /// answer, and the client then resends, as it should.
    private func transport(
        to radio: FakeIcomRadio, for definition: RadioDefinition = .Icom.ic9700(),
        password: String = "secret", selection: IcomLANConfiguration.RadioSelection = .matchingRadio,
        handshakeTimeout: Duration? = nil
    ) throws -> IcomLANTransport {
        let configuration = try IcomLANConfiguration(
            host: "127.0.0.1", controlPort: radio.controlPort, username: "user", password: password,
            radioSelection: selection)
        var timing = Self.fast
        if let handshakeTimeout { timing.handshakeTimeout = handshakeTimeout }
        return try IcomLANTransport(configuration: configuration, for: definition, timing: timing)
    }

    /// FE FE <radio> E0 03 FD: read the operating frequency.
    private let readFrequency: [UInt8] = [0xfe, 0xfe, 0xa2, 0xe0, 0x03, 0xfd]

    // MARK: Connect

    @Test func connectsAndCarriesACIVExchange() async throws {
        let radio = try makeRadio { $0.frequencyHz = 144_174_000 }
        defer { radio.stop() }
        // One login is counted below: no resend however slow the runner.
        let lan = try transport(to: radio, handshakeTimeout: .seconds(5))

        try await lan.open()
        #expect(await lan.isOpen)
        #expect(await lan.advertisedRadioName == "IC-9700")

        try await lan.write(Data(readFrequency))
        let reply = try await lan.readUntil(terminator: 0xfd, timeout: 2)
        // The radio echoed our command first; the transport removed the echo.
        #expect(Array(reply.prefix(5)) == [0xfe, 0xfe, 0xe0, 0xa2, 0x03])
        // 144.174 MHz as little-endian BCD.
        #expect(Array(reply[5..<10]) == [0x00, 0x40, 0x17, 0x44, 0x01])

        await lan.close()
        let log = radio.log
        #expect(log.logins == 1)
        #expect(log.civOpens == 1)
        #expect(log.civFrames == [readFrequency])
    }

    @Test func connectionInfoCarriesTheNegotiatedChoices() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio)
        try await lan.open()
        defer { Task { await lan.close() } }

        let packet = try #require(radio.log.connectionInfo)
        #expect(packet.count == 0x90)
        // The identity block is echoed verbatim: here the MAC-mode `0x8010` marker at offset 7.
        #expect(Array(packet[0x27..<0x29]) == [0x10, 0x80])
        #expect(String(decoding: packet[0x40..<0x47], as: UTF8.self) == "IC-9700")
        #expect(Array(packet[0x60..<0x70]) == IcomLANPacket.passcode("user"))
        #expect(packet[0x70] == 1)                 // RX on
        #expect(packet[0x72] == 0x04 && packet[0x73] == 0x04)  // 16-bit mono LPCM both ways
        #expect(packet.be32(0x74) == 48000)
        #expect(packet.be32(0x84) == 150)          // TX buffer, ms
        #expect(packet[0x88] == 1)
        // The CI-V port the radio was told about is the socket the radio then heard from.
        #expect(radio.log.clientCIVPort != 0)
        #expect(UInt16(truncatingIfNeeded: packet.be32(0x7c)) == radio.log.clientCIVPort)
    }

    @Test func resendsALoginTheRadioIgnored() async throws {
        let radio = try makeRadio { $0.dropLoginRequests = 1 }
        defer { radio.stop() }
        // The resend comes after one handshake timeout; 1 s keeps a slow
        // answer to it from drawing a third login.
        let lan = try transport(to: radio, handshakeTimeout: .seconds(1))
        try await lan.open()
        #expect(radio.log.logins == 2)
        await lan.close()
    }

    @Test func staleFramesFromAPreviousClientAreDiscarded() async throws {
        // A NAK left over from the last session must not be taken as the reply to our first command.
        let radio = try makeRadio {
            $0.staleFrames = [[0xfe, 0xfe, 0xe0, 0xa2, 0xfa, 0xfd]]
            $0.frequencyHz = 14_074_000
        }
        defer { radio.stop() }
        let lan = try transport(to: radio)
        try await lan.open()
        try await lan.write(Data(readFrequency))
        let reply = try await lan.readUntil(terminator: 0xfd, timeout: 2)
        #expect(reply[4] == 0x03)
        await lan.close()
    }

    @Test func packetsAddressedToAPreviousClientAreDropped() async throws {
        // Hamlib 5e30a4cdb (network_session.c:640-650 at 814b01163): a radio
        // still holding the previous client's stream sends one of its packets
        // (22 here) and replays that stream when asked for the gap below it.
        // Taken as ours, the replays mark 0...21 as received and the real
        // reply to our first command is dropped as a copy.
        let radio = try makeRadio {
            $0.previousStreamSequence = 22
            $0.frequencyHz = 7_074_000
        }
        defer { radio.stop() }
        let lan = try transport(to: radio)
        try await lan.open()
        try await lan.write(Data(readFrequency))
        let reply = try await lan.readUntil(terminator: 0xfd, timeout: 2)
        #expect(reply[4] == 0x03)
        #expect(Array(reply[5..<10]) == [0x00, 0x40, 0x07, 0x07, 0x00])
        #expect(radio.log.civRetransmitRequests.isEmpty)
        await lan.close()
    }

    @Test func aRadioThatDoesNotEchoStillWorks() async throws {
        let radio = try makeRadio { $0.echoesCommands = false }
        defer { radio.stop() }
        let lan = try transport(to: radio)
        try await lan.open()
        try await lan.write(Data(readFrequency))
        #expect(try await lan.readUntil(terminator: 0xfd, timeout: 2)[4] == 0x03)
        await lan.close()
    }

    /// A frame is ended at the collision byte as well as at `FD`, as the
    /// serial and TCP transports end it; the rest is the next read.
    @Test func readEndsAtACollisionByteToo() async throws {
        let radio = try makeRadio {
            $0.echoesCommands = false
            $0.responder = { _, _ in [[0xfe, 0xfe, 0xe0, 0xa2, 0xfc, 0xfd]] }
        }
        defer { radio.stop() }
        let lan = try transport(to: radio)
        try await lan.open()
        try await lan.write(Data(readFrequency))
        let head = try await lan.readUntil(terminator: 0xfd, orAnyOf: [0xfc], timeout: 2)
        #expect(Array(head) == [0xfe, 0xfe, 0xe0, 0xa2, 0xfc])
        #expect(Array(try await lan.readUntil(terminator: 0xfd, orAnyOf: [0xfc], timeout: 2)) == [0xfd])
        // Without alternates the frame still ends at `FD` only.
        try await lan.write(Data(readFrequency))
        let whole = try await lan.readUntil(terminator: 0xfd, timeout: 2)
        #expect(Array(whole) == [0xfe, 0xfe, 0xe0, 0xa2, 0xfc, 0xfd])
        await lan.close()
    }

    /// Outside a transaction (the idle reader) a parked read ends when its
    /// task is cancelled; a frame that arrives afterwards is the next read.
    /// Inside a transaction the read still waits for its frame.
    @Test func cancellingAParkedReadOutsideATransactionEndsIt() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio)
        try await lan.open()

        let clock = ContinuousClock()
        let start = clock.now
        // The bound is half the read timeout: it only has to tell a read
        // that ends at once from one that runs to its end.
        let idle = Task { try await lan.read(timeout: 30) }
        try await Task.sleep(for: .milliseconds(50))
        idle.cancel()
        await #expect(throws: CancellationError.self) { try await idle.value }
        #expect(clock.now - start < .seconds(15))

        let broadcast: [UInt8] = [0xfe, 0xfe, 0x00, 0xa2, 0x00, 0x00, 0x40, 0x07, 0x14, 0x00, 0xfd]
        radio.pushFrame(broadcast)
        #expect(Array(try await lan.read(timeout: 2)) == broadcast)

        let inTransaction = Task {
            try await CATTransactionGate.runToCompletion { try await lan.read(timeout: 5) }
        }
        try await Task.sleep(for: .milliseconds(50))
        inTransaction.cancel()
        try await Task.sleep(for: .milliseconds(50))
        radio.pushFrame(broadcast)
        #expect(Array(try await inTransaction.value) == broadcast)
        await lan.close()
    }

    // MARK: Failures

    @Test func wrongPasswordIsReportedAsAuthenticationFailure() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio, password: "wrong")
        await #expect(throws: IcomLANError.authenticationFailed) { try await lan.open() }
        #expect(!(await lan.isOpen))
        // No token was granted, so there is nothing to give back; the socket is still disconnected.
        #expect(radio.log.tokenRemoves == 0)
    }

    @Test func otherLoginRejectionsKeepTheirCode() async throws {
        let radio = try makeRadio { $0.loginError = 0x0000_0042 }
        defer { radio.stop() }
        let lan = try transport(to: radio)
        await #expect(throws: IcomLANError.loginRejected(code: 0x42)) { try await lan.open() }
    }

    @Test func aRadioThatIsNotAdvertisedIsNamedInTheError() async throws {
        let radio = try makeRadio { $0.advertised = [.init(name: "IC-7610", civAddress: 0x98)] }
        defer { radio.stop() }
        let lan = try transport(to: radio)
        await #expect(throws: IcomLANError.radioNotAdvertised(requested: "IC-9700", advertised: ["IC-7610"])) {
            try await lan.open()
        }
        // The token had been granted, so a failed connect gives it back and disconnects.
        let log = await radio.log { $0.tokenRemoves > 0 && $0.controlDisconnects > 0 }
        #expect(log.tokenRemoves == 1)
        #expect(log.controlDisconnects == 1)
    }

    @Test func aMismatchedCIVAddressIsRefused() async throws {
        let radio = try makeRadio { $0.advertised = [.init(name: "IC-9700", civAddress: 0xa4)] }
        defer { radio.stop() }
        let lan = try transport(to: radio)
        await #expect(throws: IcomLANError.civAddressMismatch(advertised: 0xa4, configured: 0xa2)) {
            try await lan.open()
        }
        let removed = await radio.log { $0.tokenRemoves > 0 }
        #expect(removed.tokenRemoves == 1)
    }

    @Test func aRadioThatOffersNoMatchingRateIsRefused() async throws {
        let radio = try makeRadio { $0.advertised = [.init(name: "IC-9700", civAddress: 0xa2, rxRates: 0x0100)] }
        defer { radio.stop() }
        let lan = try transport(to: radio)
        await #expect(throws: IcomLANError.unsupportedSampleRate(requested: 48000, advertised: [8000])) {
            try await lan.open()
        }
    }

    @Test func aRefusedConnectionInfoIsReported() async throws {
        let radio = try makeRadio { $0.statusError = 0xffff_ffff }
        defer { radio.stop() }
        let lan = try transport(to: radio)
        await #expect(throws: IcomLANError.connectionRefused(code: 0xffff_ffff)) { try await lan.open() }
        let removed = await radio.log { $0.tokenRemoves > 0 }
        #expect(removed.tokenRemoves == 1)
    }

    @Test func aRadioThatNeverAnswersTheLoginTimesOut() async throws {
        let radio = try makeRadio { $0.dropLoginRequests = 99 }
        defer { radio.stop() }
        let lan = try transport(to: radio)
        await #expect(throws: IcomLANError.handshakeTimeout(step: "login")) { try await lan.open() }
        let attempts = await radio.log { $0.logins >= 4 }
        #expect(attempts.logins == 4)
    }

    // MARK: Selection

    @Test func selectsByIndexAndByNameAmongSeveralAdvertisedRadios() async throws {
        let several: [FakeIcomRadio.Advertised] = [
            .init(name: "IC-7610", civAddress: 0x98), .init(name: "IC-9700", civAddress: 0xa2),
        ]
        let radio = try makeRadio { $0.advertised = several }
        defer { radio.stop() }

        let byDefault = try transport(to: radio)
        try await byDefault.open()
        #expect(await byDefault.advertisedRadioName == "IC-9700")
        await byDefault.close()

        let byIndex = try transport(to: radio, selection: .index(1))
        try await byIndex.open()
        #expect(await byIndex.advertisedRadioName == "IC-9700")
        await byIndex.close()

        let byName = try transport(to: radio, selection: .name("ic-9700"))
        try await byName.open()
        #expect(await byName.advertisedRadioName == "IC-9700")
        await byName.close()

        let outOfRange = try transport(to: radio, selection: .index(5))
        await #expect(throws: IcomLANError.radioNotAdvertised(requested: "index 5", advertised: ["IC-7610", "IC-9700"])) {
            try await outOfRange.open()
        }
    }

    // MARK: Keepalive and teardown

    @Test func keepsTheSessionAliveWithIdlesAndPings() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio)
        try await lan.open()
        try await Task.sleep(for: .milliseconds(400))
        let log = radio.log
        #expect(log.controlPings >= 3)
        #expect(log.civPings >= 3)
        await lan.close()
    }

    @Test func closeGivesTheTokenBackAndDisconnectsEverySocket() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio)
        try await lan.open()
        try await lan.write(Data(readFrequency))
        _ = try await lan.readUntil(terminator: 0xfd, timeout: 2)
        await lan.close()
        let log = await radio.log {
            $0.civCloses > 0 && $0.tokenRemoves > 0 && $0.civDisconnects > 0 && $0.controlDisconnects > 0
        }
        #expect(log.civCloses == 1)
        // Hamlib's stream close carries send sequence 0 whatever was sent before
        // (`network_session.c:2955`); found by hamlib-icom-lan-diff.py.
        let close = try #require(log.civPackets.last { $0.count == 0x16 && $0[0x15] == 0x00 })
        #expect(Array(close[0x13...0x14]) == [0x00, 0x00])
        #expect(log.tokenRemoves == 1)
        #expect(log.civDisconnects == 1)
        #expect(log.controlDisconnects == 1)
        #expect(!(await lan.isOpen))
    }

    @Test func aDisconnectFromTheRadioEndsTheSession() async throws {
        let radio = try makeRadio()
        defer { radio.stop() }
        let lan = try transport(to: radio)
        try await lan.open()
        radio.disconnectClient()
        try await Task.sleep(for: .milliseconds(150))
        await #expect(throws: IcomLANError.sessionLost(reason: .peerDisconnected)) {
            try await lan.write(Data(readFrequency))
        }
        await lan.close()
    }

    // MARK: Lifecycle edges (pre-v1.5.0 review P3)

    /// `close()` during `open()` ends the handshake at once; before, it was a
    /// no-op and each step kept retrying to its timeout.
    @Test func closingDuringOpenEndsTheHandshake() async throws {
        let radio = try makeRadio { $0.silent = true }
        defer { radio.stop() }
        let configuration = try IcomLANConfiguration(
            host: "127.0.0.1", controlPort: radio.controlPort, username: "user", password: "secret")
        let slow = IcomLANTiming(
            handshakeAttempts: 20, handshakeTimeout: .seconds(1), idleInterval: .milliseconds(20),
            pingInterval: .milliseconds(60), tokenRenewal: .seconds(60), disconnectGrace: .milliseconds(20),
            civDrainQuiet: .milliseconds(30), civDrainTotal: .milliseconds(120), tick: .milliseconds(10))
        let lan = try IcomLANTransport(configuration: configuration, for: .Icom.ic9700(), timing: slow)

        let started = ContinuousClock.now
        let opening = Task { try await lan.open() }
        try await Task.sleep(for: .milliseconds(100))
        await lan.close()
        await #expect(throws: RigError.notConnected) { try await opening.value }
        // Before, 20 attempts × 1 s = 20 s; half of that leaves a loaded
        // runner room (20 × 150 ms against 1.5 s did not).
        #expect(ContinuousClock.now - started < .seconds(10))
        #expect(await !lan.isOpen)
    }

    @Test func aStatusReplyWithoutACIVPortIsRefused() async throws {
        let radio = try makeRadio { $0.reportsCIVPort = false }
        defer { radio.stop() }
        let lan = try transport(to: radio)
        await #expect(throws: IcomLANError.invalidResponse("status reply has no CI-V port")) { try await lan.open() }
        #expect(await !lan.isOpen)
    }

    // MARK: Construction

    @Test func credentialsLongerThanSixteenBytesAreRefused() {
        #expect(throws: IcomLANError.credentialTooLong(field: "password")) {
            try IcomLANConfiguration(host: "h", username: "u", password: String(repeating: "x", count: 17))
        }
        #expect(throws: IcomLANError.credentialTooLong(field: "username")) {
            try IcomLANConfiguration(host: "h", username: String(repeating: "é", count: 9), password: "p")
        }
        #expect(throws: Never.self) {
            try IcomLANConfiguration(host: "h", username: String(repeating: "u", count: 16), password: "p")
        }
    }

    /// Pre-v1.5.0 review P2: characters the substitution table cannot carry
    /// are refused, instead of failing later as a wrong password.
    @Test(arguments: ["pässword", "tab\there", "emoji🙂", "\u{7f}"])
    func credentialsOutsidePrintableASCIIAreRefused(text: String) {
        #expect(throws: IcomLANError.credentialNotEncodable(field: "password")) {
            try IcomLANConfiguration(host: "h", username: "u", password: text)
        }
        #expect(throws: IcomLANError.credentialNotEncodable(field: "username")) {
            try IcomLANConfiguration(host: "h", username: text, password: "p")
        }
        #expect(throws: Never.self) {
            try IcomLANConfiguration(host: "h", username: " !~user", password: "P@ss w0rd~")
        }
    }

    /// Pre-v1.5.0 review P1: printing or dumping a configuration hides the password.
    @Test func descriptionsRedactThePassword() throws {
        let configuration = try IcomLANConfiguration(host: "radio.local", username: "op", password: "hunter2")
        var dumped = ""
        dump(configuration, to: &dumped)
        for text in ["\(configuration)", String(reflecting: configuration), dumped] {
            #expect(!text.contains("hunter2"), "\(text)")
            #expect(text.contains("<redacted>") && text.contains("radio.local"), "\(text)")
        }
        #expect(configuration.password == "hunter2")
    }

    @Test func onlyTheSixLANRadiosAreAccepted() throws {
        let configuration = try IcomLANConfiguration(host: "h", username: "u", password: "p")
        for radio: RadioDefinition in [
            .Icom.ic705(), .Icom.ic7300MK2(), .Icom.ic7610(), .Icom.ic7760(), .Icom.ic905(), .Icom.ic9700(),
        ] {
            #expect(throws: Never.self, "\(radio.model)") { _ = try IcomLANTransport(configuration: configuration, for: radio) }
        }
        #expect(throws: IcomLANError.unsupportedRadio("IC-7300")) {
            _ = try IcomLANTransport(configuration: configuration, for: .Icom.ic7300())
        }
        #expect(throws: IcomLANError.unsupportedRadio("IC-7600")) {
            _ = try IcomLANTransport(configuration: configuration, for: .Icom.ic7600())
        }
    }

    // MARK: Through the controller

    @Test func theControllerDrivesTheRadioOverTheLAN() async throws {
        let radio = try makeRadio { $0.frequencyHz = 144_200_000 }
        defer { radio.stop() }
        let lan = try transport(to: radio)
        let rig = try RigController(radio: .Icom.ic9700(), transport: lan)
        try await rig.connect()
        #expect(try await rig.frequency(vfo: .a, cached: false) == 144_200_000)
        try await rig.setFrequency(145_500_000, vfo: .a)
        #expect(radio.frequencyHz == 145_500_000)
        #expect(try await rig.frequency(vfo: .a, cached: false) == 145_500_000)
        await rig.disconnect()
        let removed = await radio.log { $0.tokenRemoves > 0 }
        #expect(removed.tokenRemoves == 1)
    }
}
