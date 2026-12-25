import Foundation

// The connect sequence, one function per stage, in the order Hamlib's
// `icom_network_session_handshake` runs them (upstream `bdd8272`):
//
//   probe/present -> ready -> login -> token create -> capabilities
//   -> open data sockets -> connection info -> status
//   -> point data sockets at the assigned ports -> CI-V stream open
//
// A failure after the control socket is up hands back what the radio granted
// (see `IcomLANSession.abortConnect`).

extension IcomLANSession {
    func handshake() async throws {
        socketFailureDetail = nil
        try await stageControl()
        try await stageLogin()
        try await stageCapabilities()
        let ports = try reserveDataPorts()
        try await stageConnectionInfo(localCIVPort: ports.civ, localAudioPort: ports.audio)
    }

    // MARK: Stages

    /// Opens the control socket and completes the discovery exchange the radio
    /// requires before it will accept a login.
    private func stageControl() async throws {
        let socket = try await openSocket(.control, port: configuration.controlPort)
        addChannel(.control, makeChannel(socket))
        startReader(.control)
        startKeepalive()
        try await exchange(.control, send: .probe, expect: .present, step: "probe")
        try await exchange(.control, send: .ready, expect: .ready, step: "ready")
    }

    /// Authenticates. On success the session holds the token every later
    /// request must carry.
    private func stageLogin() async throws {
        authInnerSequence = 0x30  // the value the radio expects
        tokenRequest = 0x1234     // echoed back in token responses; one exchange is ever in flight
        let packet = IcomLANPacket.login(
            username: configuration.username, password: configuration.password,
            clientName: configuration.clientName, innerSequence: authInnerSequence,
            tokenRequest: tokenRequest, token: 0, sequence: nextSequence(.control),
            localID: id(.control), remoteID: remote(.control))
        authInnerSequence &+= 1
        let reply = try await request(packet, on: .control, expect: .loginResponse, step: "login")
        let response = try IcomLANPacket.parseLoginResponse(reply)
        guard response.error == 0 else {
            throw response.error == IcomLAN.loginErrorCredentials
                ? IcomLANError.authenticationFailed : IcomLANError.loginRejected(code: response.error)
        }
        token = response.token
    }

    /// Creates the session token; the radio answers with its capability list,
    /// from which the radio to use is selected.
    private func stageCapabilities() async throws {
        let packet = IcomLANPacket.token(
            request: .create, innerSequence: authInnerSequence, tokenRequest: tokenRequest, token: token,
            authID: nil, sequence: nextSequence(.control), localID: id(.control), remoteID: remote(.control))
        authInnerSequence &+= 1
        let reply = try await request(packet, on: .control, expect: .capabilities, step: "capabilities")
        try applyCapabilities(try IcomLANPacket.parseCapabilities(reply))
    }

    private func applyCapabilities(_ capabilities: IcomLAN.Capabilities) throws {
        guard !capabilities.radios.isEmpty else {
            throw IcomLANError.invalidResponse("no usable radio in the capabilities response")
        }
        let index: Int?
        let requested: String
        switch configuration.radioSelection {
        case .matchingRadio:
            requested = expectedRadioName
            index = IcomLANPacket.selectRadio(in: capabilities, index: nil, name: expectedRadioName)
        case .name(let name):
            requested = name
            index = IcomLANPacket.selectRadio(in: capabilities, index: nil, name: name)
        case .index(let position):
            requested = "index \(position)"
            index = IcomLANPacket.selectRadio(in: capabilities, index: position, name: nil)
        }
        guard let index else {
            throw IcomLANError.radioNotAdvertised(
                requested: requested, advertised: capabilities.radios.map(\.name))
        }
        let selected = capabilities.radios[index]

        // Commands go to the definition's CI-V address; a radio set to another
        // address would just time out, so say so now. (Hamlib adopts the
        // advertised address silently; owner decision 5 chose to throw.)
        guard selected.civAddress == configuredCIVAddress else {
            throw IcomLANError.civAddressMismatch(advertised: selected.civAddress, configured: configuredCIVAddress)
        }
        guard IcomLANPacket.rateSupported(selected.rxRates, hertz: Self.sampleRate) else {
            throw IcomLANError.unsupportedSampleRate(
                requested: Self.sampleRate, advertised: IcomLANPacket.rates(in: selected.rxRates))
        }
        radioIdentity = selected.identity
        radioName = selected.name
        setRadio(IcomLANRadioInfo(
            name: selected.name, civAddress: selected.civAddress, baudRate: selected.baudRate,
            usesMAC: selected.usesMAC,
            transmitAudioAvailable: selected.txRates != 0
                && IcomLANPacket.rateSupported(selected.txRates, hertz: Self.sampleRate)))
    }

    /// Audio is not carried in this milestone, but the connection-info request
    /// still has to name a codec and rate (Hamlib's defaults: 16-bit mono LPCM at 48 kHz).
    static let sampleRate = 48000
    static let codec = IcomLAN.Codec.lpcm16.rawValue
    static let transmitBufferMilliseconds: UInt32 = 150

    /// The CI-V and audio sockets are created before connection info, because
    /// the request has to tell the radio which local ports to send to.
    private func reserveDataPorts() throws -> (civ: UInt16, audio: UInt16) {
        // Fails only if the system has no socket or port to give.
        guard let ports = IcomLANSocket.reserveLocalPorts(2) else {
            throw IcomLANError.invalidHost(configuration.host)
        }
        return (ports[0], ports[1])
    }

    /// Asks for the streams this session wants, reads back the ports the radio
    /// assigned, then brings the CI-V stream up.
    private func stageConnectionInfo(localCIVPort: UInt16, localAudioPort: UInt16) async throws {
        let info = IcomLAN.ConnectionInfoRequest(
            innerSequence: authInnerSequence, tokenRequest: tokenRequest, token: token,
            identity: radioIdentity, radioName: radioName, username: configuration.username,
            rxEnable: true, txEnable: radio?.transmitAudioAvailable ?? false,
            rxCodec: Self.codec, txCodec: Self.codec,
            rxRate: UInt32(Self.sampleRate), txRate: UInt32(Self.sampleRate),
            civPort: localCIVPort, audioPort: localAudioPort,
            txBufferMilliseconds: Self.transmitBufferMilliseconds, convertAudio: true)
        authInnerSequence &+= 1
        let packet = IcomLANPacket.connectionInfo(
            info, sequence: nextSequence(.control), localID: id(.control), remoteID: remote(.control))
        let reply = try await request(packet, on: .control, expect: .status, step: "connection info")
        let status = try IcomLANPacket.parseStatus(reply)
        guard status.error == 0 else { throw IcomLANError.connectionRefused(code: status.error) }
        // Hamlib uses the port as given (`network_session.c:2154`); a zero port
        // would only show later as a CI-V probe timeout.
        guard status.civPort != 0 else { throw IcomLANError.invalidResponse("status reply has no CI-V port") }

        let localAddress = channels[.control].map { Self.dotted($0.socket.localIPv4) }
        let civSocket = try await openSocket(
            .civ, port: status.civPort, localPort: localCIVPort, localAddress: localAddress)
        addChannel(.civ, makeChannel(civSocket))
        startReader(.civ)

        // Audio is optional: a session without an audio port still carries CI-V.
        if status.audioPort != 0,
           let audioSocket = try? await IcomLANSocket.open(
            role: .audio, host: configuration.host, port: status.audioPort,
            localPort: localAudioPort, localAddress: localAddress) {
            addChannel(.audio, makeChannel(audioSocket))
            startReader(.audio)
        }

        try await exchange(.civ, send: .probe, expect: .present, step: "CI-V probe")
        try await exchange(.civ, send: .ready, expect: .ready, step: "CI-V ready")
        // Opens the CI-V stream. The radio needs the full probe and ready
        // exchange on this socket before it accepts the open.
        let open = IcomLANPacket.openClose(
            magic: 0x04, sendSequence: civSendSequence, sequence: nextSequence(.civ),
            localID: id(.civ), remoteID: remote(.civ))
        sendTracked(open, on: .civ)
    }

    // MARK: Helpers

    /// Opens a socket to the radio, keeping the system error behind a
    /// failure for the reconnect history (``socketFailureDetail``).
    private func openSocket(
        _ role: IcomLAN.SocketRole, port: UInt16, localPort: UInt16? = nil, localAddress: String? = nil
    ) async throws -> IcomLANSocket {
        do {
            return try await IcomLANSocket.openReportingFailure(
                role: role, host: configuration.host, port: port, localPort: localPort,
                localAddress: localAddress)
        } catch let failure as IcomLANSocket.OpenFailure {
            socketFailureDetail = "\(role) \(failure.detail)"
            throw failure.error
        }
    }

    /// A channel for a newly opened socket, with the id the radio will know it by.
    private func makeChannel(_ socket: IcomLANSocket) -> Channel {
        var channel = Channel(
            socket: socket, localID: IcomLANPacket.makeID(ipv4: socket.localIPv4, port: socket.localPort),
            lastHeard: .now)
        // The radio numbers a stream's tracked packets from 0 (the login reply
        // on the control socket, the first CI-V frame on the CI-V socket), so a
        // lost first packet is noticed from the gap the next leaves
        // (`network_session.c:357`).
        channel.rx.expect(first: 0)
        return channel
    }

    private static func dotted(_ octets: (UInt8, UInt8, UInt8, UInt8)) -> String {
        "\(octets.0).\(octets.1).\(octets.2).\(octets.3)"
    }

    /// Sends a bare control opcode and waits for the radio's matching answer,
    /// resending the request if it does not arrive in time. Anything else that
    /// shows up meanwhile is discarded rather than accepted.
    private func exchange(
        _ role: IcomLAN.SocketRole, send control: IcomLAN.Control, expect: IcomLAN.Control, step: String
    ) async throws {
        for _ in 0..<timing.handshakeAttempts {
            sendControl(control, on: role)
            let reply = await awaitPacket(role, timeout: timing.handshakeTimeout) { packet, kind in
                kind == .control && packet.le16(0x04) == expect.rawValue
            }
            if reply != nil { return }
            try Task.checkCancellation()
            if connectAbandoned { throw RigError.notConnected }
        }
        throw IcomLANError.handshakeTimeout(step: step)
    }

    /// Sends a tracked request and waits for the reply kind it earns, resending
    /// the same packet (same sequence) when none arrives in time.
    private func request(
        _ packet: [UInt8], on role: IcomLAN.SocketRole, expect: IcomLAN.PacketKind, step: String
    ) async throws -> [UInt8] {
        for attempt in 0..<timing.handshakeAttempts {
            if attempt == 0 { sendTracked(packet, on: role) } else { sendUntracked(packet, on: role) }
            if let reply = await awaitPacket(role, timeout: timing.handshakeTimeout, accept: { _, kind in kind == expect }) {
                return reply
            }
            try Task.checkCancellation()
            if connectAbandoned { throw RigError.notConnected }
        }
        throw IcomLANError.handshakeTimeout(step: step)
    }
}
