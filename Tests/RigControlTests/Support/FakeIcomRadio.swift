import Foundation
import Darwin
@testable import RigControl

/// An in-process stand-in for an Icom radio's network server: three UDP
/// sockets on 127.0.0.1 and a thread that answers the handshake, so the LAN
/// session can be exercised end to end without hardware.
///
/// Modelled on Hamlib's `test/icom_network_mock.c` (upstream `bdd8272`,
/// copyright (c) 2026 Mikael Nousiainen OH3BHX, LGPL-2.1-or-later): it
/// answers probe/ready on every socket, login, token create (capabilities),
/// connection info (status with the assigned ports), pings, and the CI-V
/// stream. Like the real radio it echoes each CI-V command before answering.
/// It is a simulator written from Hamlib's behaviour, not a recording of a radio.
///
/// BSD sockets rather than Network.framework: a deterministic, dependency-free
/// peer for tests. Shared state sits behind one lock.
final class FakeIcomRadio: @unchecked Sendable {
    struct Advertised {
        var name: String
        var civAddress: UInt8
        var rxRates: UInt16 = 0x8b01
        var txRates: UInt16 = 0x8b01
    }

    static let serverID: UInt32 = 0xA1A2_A3A4
    static let token: UInt32 = 0x9999

    private let lock = NSLock()
    private var controlFD: Int32 = -1
    private var civFD: Int32 = -1
    private var audioFD: Int32 = -1
    private var thread: Thread?
    private var stopping = false

    let controlPort: UInt16
    let civPort: UInt16
    let audioPort: UInt16

    // MARK: Behaviour (set before connecting)

    var advertised: [Advertised] = [Advertised(name: "IC-9700", civAddress: 0xA2)]
    var username = "user"
    var password = "secret"
    /// Overrides the login result when non-zero.
    var loginError: UInt32 = 0
    /// Error word returned for the connection-info request.
    var statusError: UInt32 = 0
    /// Report audio port 0, as a radio with no audio path would.
    var reportsAudioPort = true
    /// Frames flushed when the CI-V stream opens (a previous client's leftovers).
    var staleFrames: [[UInt8]] = []
    /// Answers a CI-V command frame with response frames. The command is echoed first.
    var responder: ([UInt8], FakeIcomRadio) -> [[UInt8]] = { frame, radio in radio.defaultResponse(to: frame) }
    /// Whether to echo each command back before answering, as the radio does.
    var echoesCommands = true
    /// Ignore the first N login requests, to exercise the client's resend.
    var dropLoginRequests = 0

    // MARK: Observations

    private var _log = Log()
    struct Log {
        var controlPackets: [[UInt8]] = []
        var civPackets: [[UInt8]] = []
        var civFrames: [[UInt8]] = []
        var tokenRemoves = 0
        var tokenRenews = 0
        var controlDisconnects = 0
        var civDisconnects = 0
        var civOpens = 0
        var civCloses = 0
        var logins = 0
        var connectionInfo: [UInt8]?
        var civPings = 0
        var controlPings = 0
        var retransmitRequests = 0
        var clientCIVPort: UInt16 = 0
    }
    var log: Log { lock.lock(); defer { lock.unlock() }; return _log }

    // MARK: Radio state used by the default responder

    private var _frequencyHz: UInt64 = 144_200_000
    var frequencyHz: UInt64 {
        get { lock.lock(); defer { lock.unlock() }; return _frequencyHz }
        set { lock.lock(); _frequencyHz = newValue; lock.unlock() }
    }

    // MARK: Server state (touched only on the server thread)

    private var controlSequence: UInt16 = 0
    private var civSequence: UInt16 = 0
    private var civPeer: sockaddr_in?
    private var controlPeer: sockaddr_in?
    private var controlClientID: UInt32 = 0

    init() throws {
        func makeSocket() throws -> (Int32, UInt16) {
            let descriptor = socket(AF_INET, SOCK_DGRAM, 0)
            guard descriptor >= 0 else { throw POSIXError(.EIO) }
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            let bound = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard bound == 0 else { Darwin.close(descriptor); throw POSIXError(.EADDRINUSE) }
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            _ = withUnsafeMutablePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
            }
            return (descriptor, UInt16(bigEndian: address.sin_port))
        }
        (controlFD, controlPort) = try makeSocket()
        (civFD, civPort) = try makeSocket()
        (audioFD, audioPort) = try makeSocket()
    }

    func start() {
        let server = Thread { [self] in run() }
        server.name = "FakeIcomRadio"
        thread = server
        server.start()
    }

    func stop() {
        lock.lock()
        stopping = true
        lock.unlock()
        // The poll loop wakes within its timeout and exits; sockets are closed after.
        Thread.sleep(forTimeInterval: 0.08)
        for descriptor in [controlFD, civFD, audioFD] { Darwin.close(descriptor) }
    }

    deinit {}

    // MARK: Server loop

    private func run() {
        var buffer = [UInt8](repeating: 0, count: 2048)
        while true {
            lock.lock(); let done = stopping; lock.unlock()
            if done { return }
            var fds = [
                pollfd(fd: controlFD, events: Int16(POLLIN), revents: 0),
                pollfd(fd: civFD, events: Int16(POLLIN), revents: 0),
                pollfd(fd: audioFD, events: Int16(POLLIN), revents: 0),
            ]
            guard poll(&fds, 3, 20) > 0 else { continue }
            for (index, descriptor) in fds.enumerated() where descriptor.revents & Int16(POLLIN) != 0 {
                var from = sockaddr_in()
                var fromLength = socklen_t(MemoryLayout<sockaddr_in>.size)
                let received = withUnsafeMutablePointer(to: &from) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        recvfrom(descriptor.fd, &buffer, buffer.count, 0, $0, &fromLength)
                    }
                }
                guard received > 0 else { continue }
                let packet = Array(buffer[0..<received])
                switch index {
                case 0: handleControl(packet, from: from)
                case 1: handleCIV(packet, from: from)
                default: handleAudio(packet, from: from)
                }
            }
        }
    }

    private func send(_ packet: [UInt8], on descriptor: Int32, to address: sockaddr_in) {
        var destination = address
        _ = withUnsafePointer(to: &destination) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(descriptor, packet, packet.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
    }

    private func replyCommon(
        _ packet: [UInt8], role: IcomLAN.SocketRole, descriptor: Int32, from: sockaddr_in
    ) -> IcomLAN.PacketKind {
        let kind = IcomLANPacket.classify(packet, role: role)
        let client = packet.count >= 16 ? packet.be32(0x08) : 0
        switch kind {
        case .control:
            switch packet.le16(0x04) {
            case IcomLAN.Control.probe.rawValue:
                send(IcomLANPacket.control(.present, sequence: 0, localID: Self.serverID, remoteID: client),
                     on: descriptor, to: from)
            case IcomLAN.Control.ready.rawValue:
                send(IcomLANPacket.control(.ready, sequence: 0, localID: Self.serverID, remoteID: client),
                     on: descriptor, to: from)
            default: break
            }
        case .ping:
            if packet[0x10] == 0 {
                var reply = packet
                reply[0x10] = 1
                reply.putBE32(Self.serverID, at: 0x08)
                reply.putBE32(client, at: 0x0c)
                send(reply, on: descriptor, to: from)
            }
        default: break
        }
        return kind
    }

    private func handleControl(_ packet: [UInt8], from: sockaddr_in) {
        let kind = replyCommon(packet, role: .control, descriptor: controlFD, from: from)
        let client = packet.count >= 16 ? packet.be32(0x08) : 0
        lock.lock()
        controlPeer = from
        controlClientID = client
        _log.controlPackets.append(packet)
        switch kind {
        case .ping: _log.controlPings += 1
        case .retransmit: _log.retransmitRequests += 1
        case .control where packet.le16(0x04) == IcomLAN.Control.disconnect.rawValue: _log.controlDisconnects += 1
        case .token:
            if packet[0x15] == IcomLAN.TokenRequest.remove.rawValue { _log.tokenRemoves += 1 }
            if packet[0x15] == IcomLAN.TokenRequest.renew.rawValue { _log.tokenRenews += 1 }
        case .login: _log.logins += 1
        default: break
        }
        let skipLogin = kind == .login && dropLoginRequests > 0
        if skipLogin { dropLoginRequests -= 1 }
        let snapshot = (advertised, username, password, loginError, statusError, reportsAudioPort)
        lock.unlock()

        switch kind {
        case .login where !skipLogin:
            var error = snapshot.3
            let user = Array(packet[0x40..<0x50]), secret = Array(packet[0x50..<0x60])
            if user != IcomLANPacket.passcode(snapshot.1) || secret != IcomLANPacket.passcode(snapshot.2) {
                error = IcomLAN.loginErrorCredentials
            }
            var response = IcomLANPacket.blank(
                length: 0x60, type: 0, sequence: nextControlSequence(), localID: Self.serverID, remoteID: client)
            response.putBE16(packet.be16(0x1a), at: 0x1a)
            response.putBE32(Self.token, at: 0x1c)
            response.putBE16(packet.be16(0x16), at: 0x20)
            response.putLE32(error, at: 0x30)
            response.putFixed("FTTH".utf8, at: 0x40, width: 16)
            send(response, on: controlFD, to: from)
        case .token where packet[0x15] == IcomLAN.TokenRequest.create.rawValue:
            send(capabilities(snapshot.0, client: client), on: controlFD, to: from)
        case .connectionInfo:
            lock.lock()
            _log.connectionInfo = packet
            _log.clientCIVPort = UInt16(truncatingIfNeeded: packet.be32(0x7c))
            lock.unlock()
            var status = IcomLANPacket.blank(
                length: 0x50, type: 0, sequence: nextControlSequence(), localID: Self.serverID, remoteID: client)
            status.putLE32(snapshot.4, at: 0x30)
            status.putBE16(civPort, at: 0x42)
            status.putBE16(snapshot.5 ? audioPort : 0, at: 0x46)
            send(status, on: controlFD, to: from)
        default:
            break
        }
    }

    private func nextControlSequence() -> UInt16 {
        defer { controlSequence &+= 1 }
        return controlSequence
    }

    private func capabilities(_ radios: [Advertised], client: UInt32) -> [UInt8] {
        var packet = IcomLANPacket.blank(
            length: 0x42 + radios.count * 0x66, type: 0, sequence: nextControlSequence(),
            localID: Self.serverID, remoteID: client)
        packet.putBE16(UInt16(radios.count), at: 0x40)
        for (index, radio) in radios.enumerated() {
            let base = 0x42 + index * 0x66
            packet.putLE16(IcomLAN.commonCapMAC, at: base + 0x07)
            packet.putFixed([0x00, 0x90, 0xc7, 0x15, 0xae, 0x02], at: base + 0x0a, width: 6)
            packet[base + 0x0f] = UInt8(index)
            packet.putFixed(radio.name.utf8, at: base + 0x10, width: 32)
            packet.putFixed("ICOM_VAUDIO".utf8, at: base + 0x30, width: 32)
            packet.putLE16(0x073f, at: base + 0x50)
            packet[base + 0x52] = radio.civAddress
            packet.putLE16(radio.rxRates, at: base + 0x53)
            packet.putLE16(radio.txRates, at: base + 0x55)
            packet.putBE32(19200, at: base + 0x5a)
        }
        return packet
    }

    private func handleCIV(_ packet: [UInt8], from: sockaddr_in) {
        let kind = replyCommon(packet, role: .civ, descriptor: civFD, from: from)
        let client = packet.count >= 16 ? packet.be32(0x08) : 0
        lock.lock()
        _log.civPackets.append(packet)
        if kind == .ping { _log.civPings += 1 }
        if kind == .control, packet.le16(0x04) == IcomLAN.Control.disconnect.rawValue { _log.civDisconnects += 1 }
        lock.unlock()

        switch kind {
        case .openClose:
            if packet[0x15] == 0x04 {
                lock.lock(); civPeer = from; _log.civOpens += 1; let stale = staleFrames; lock.unlock()
                for frame in stale { sendCIV(frame, to: from, client: client) }
            } else {
                lock.lock(); _log.civCloses += 1; lock.unlock()
            }
        case .civ:
            guard let civ = try? IcomLANPacket.parseCIV(packet) else { return }
            lock.lock()
            _log.civFrames.append(civ.frame)
            let echo = echoesCommands
            let respond = responder
            lock.unlock()
            if echo { sendCIV(civ.frame, to: from, client: client) }
            for reply in respond(civ.frame, self) { sendCIV(reply, to: from, client: client) }
        default:
            break
        }
    }

    private func handleAudio(_ packet: [UInt8], from: sockaddr_in) {
        _ = replyCommon(packet, role: .audio, descriptor: audioFD, from: from)
    }

    private func sendCIV(_ frame: [UInt8], to address: sockaddr_in, client: UInt32) {
        let sequence = civSequence
        civSequence &+= 1
        if let packet = try? IcomLANPacket.civ(
            frame: frame, reply: 0xc0, sendSequence: 0, sequence: sequence, localID: Self.serverID, remoteID: client) {
            send(packet, on: civFD, to: address)
        }
    }

    /// Tells the client the session is over, as the radio does when another
    /// client takes it: an unsolicited status packet with the disconnect flag.
    func disconnectClient() {
        lock.lock(); let peer = controlPeer; let client = controlClientID; lock.unlock()
        guard let peer else { return }
        var status = IcomLANPacket.blank(
            length: 0x50, type: 0, sequence: nextControlSequence(), localID: Self.serverID, remoteID: client)
        status[0x40] = 1
        send(status, on: controlFD, to: peer)
    }

    /// Sends a frame to the connected client unprompted, as a transceive broadcast would.
    func pushFrame(_ frame: [UInt8]) {
        lock.lock(); let peer = civPeer; lock.unlock()
        guard let peer else { return }
        sendCIV(frame, to: peer, client: 0)
    }

    // MARK: Default CI-V responder

    /// A minimal radio: read frequency (`03`) returns the current value, set
    /// frequency (`05`) stores it, everything else is acknowledged.
    func defaultResponse(to frame: [UInt8]) -> [[UInt8]] {
        guard frame.count >= 6, frame[0] == 0xfe, frame[1] == 0xfe else { return [] }
        let radioAddress = frame[2], controller = frame[3], command = frame[4]
        let ack: [UInt8] = [0xfe, 0xfe, controller, radioAddress, 0xfb, 0xfd]
        switch command {
        case 0x03:
            var digits: [UInt8] = []
            var remaining = frequencyHz
            for _ in 0..<5 {
                let low = UInt8(remaining % 10); remaining /= 10
                let high = UInt8(remaining % 10); remaining /= 10
                digits.append(low | high << 4)
            }
            return [[0xfe, 0xfe, controller, radioAddress, 0x03] + digits + [0xfd]]
        case 0x05:
            var value: UInt64 = 0
            for byte in frame[5..<10].reversed() { value = value * 100 + UInt64(byte >> 4) * 10 + UInt64(byte & 0x0f) }
            frequencyHz = value
            return [ack]
        default:
            return [ack]
        }
    }
}
