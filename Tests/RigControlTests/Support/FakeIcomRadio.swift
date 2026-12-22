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
    /// Report CI-V port 0, as a malformed status reply would.
    var reportsCIVPort = true
    /// Frames flushed when the CI-V stream opens (a previous client's leftovers).
    var staleFrames: [[UInt8]] = []
    /// When non-nil, the radio still holds a previous client's CI-V stream:
    /// on open it sends one packet of that stream, numbered this, addressed
    /// to ``previousClientID``, and answers retransmit requests below it with
    /// that stream's packets (Hamlib `5e30a4cdb`, `network_session.c:640-650`
    /// at 814b01163).
    var previousStreamSequence: UInt16?
    static let previousClientID: UInt32 = 0x0BAD_C0DE
    /// Answers a CI-V command frame with response frames. The command is echoed first.
    var responder: ([UInt8], FakeIcomRadio) -> [[UInt8]] = { frame, radio in radio.defaultResponse(to: frame) }
    /// Whether to echo each command back before answering, as the radio does.
    var echoesCommands = true
    /// Ignore the first N login requests, to exercise the client's resend.
    var dropLoginRequests = 0
    /// Send an idle on the CI-V stream every ~30 ms, numbered in the same
    /// sequence as the frames, as a real radio does. A lost frame shows up as
    /// a gap when the next idle arrives.
    var sendsIdles = true

    // MARK: Fault injection (thread-safe; change at any time)

    private var _silent = false
    private var _dropNextFrames = 0
    private var _duplicateFrames = false
    private var _reorderNext = false
    /// Stop sending anything to the client, pings included.
    var silent: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _silent }
        set { lock.lock(); _silent = newValue; lock.unlock() }
    }
    /// Lose the next N CI-V frame packets on the way to the client (idles are not lost).
    var dropNextFrames: Int {
        get { lock.lock(); defer { lock.unlock() }; return _dropNextFrames }
        set { lock.lock(); _dropNextFrames = newValue; lock.unlock() }
    }
    /// Send every CI-V frame packet twice.
    var duplicateFrames: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _duplicateFrames }
        set { lock.lock(); _duplicateFrames = newValue; lock.unlock() }
    }
    /// Deliver the next CI-V frame packet after the packet that follows it.
    var reorderNextFrame: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _reorderNext }
        set { lock.lock(); _reorderNext = newValue; lock.unlock() }
    }

    // MARK: Observations

    private var _log = Log()
    struct Log {
        var controlPackets: [[UInt8]] = []
        var civPackets: [[UInt8]] = []
        var audioPackets: [[UInt8]] = []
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
        /// Sequences the client asked for again on the CI-V socket, one entry per request.
        var civRetransmitRequests: [[UInt16]] = []
    }
    var log: Log { lock.lock(); defer { lock.unlock() }; return _log }

    /// The log once `condition` holds, or as it stands after three seconds.
    /// Datagrams the client has sent may not yet have reached this radio's
    /// queue, so assertions about them must wait rather than read at once.
    func log(until condition: (Log) -> Bool) async -> Log {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !condition(log), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return log
    }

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
    private var civClientID: UInt32 = 0
    /// CI-V packets sent, by sequence, for retransmit requests.
    private var civSent: [UInt16: [UInt8]] = [:]
    private var heldPacket: [UInt8]?
    private var lastIdle = Date.distantPast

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
            sendIdleIfDue()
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
        if silent { return }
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
                // A new client numbers its stream from scratch, and so does the radio.
                lock.lock()
                if role == .control { controlSequence = 0 } else if role == .civ { civSequence = 0; civSent = [:]; heldPacket = nil }
                lock.unlock()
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
        let snapshot = (advertised, username, password, loginError, statusError, reportsAudioPort, reportsCIVPort)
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
            status.putBE16(snapshot.6 ? civPort : 0, at: 0x42)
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
        case .retransmit:
            let sequences = Self.requestedSequences(packet)
            lock.lock()
            _log.civRetransmitRequests.append(sequences)
            let previous = previousStreamSequence
            lock.unlock()
            let replay = sequences.compactMap { sequence -> [UInt8]? in
                if let previous, sequence < previous { return previousStreamPacket(sequence) }
                lock.lock(); defer { lock.unlock() }
                return civSent[sequence]
            }
            for packet in replay { send(packet, on: civFD, to: from) }
        case .openClose:
            if packet[0x15] == 0x04 {
                lock.lock(); civPeer = from; civClientID = client; _log.civOpens += 1; let stale = staleFrames
                let previous = previousStreamSequence; lock.unlock()
                if let previous, let packet = previousStreamPacket(previous) { send(packet, on: civFD, to: from) }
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
        lock.lock(); _log.audioPackets.append(packet); lock.unlock()
        _ = replyCommon(packet, role: .audio, descriptor: audioFD, from: from)
    }

    /// The sequences in a retransmit request: one in the header, or `(first, last)` pairs.
    private static func requestedSequences(_ packet: [UInt8]) -> [UInt16] {
        guard packet.count > 0x10 else { return [packet.le16(0x06)] }
        return stride(from: 0x10, to: packet.count - 3, by: 4).map { packet.le16($0) }
    }

    /// Sends a CI-V frame as the next numbered packet, applying the fault knobs.
    private func sendCIV(_ frame: [UInt8], to address: sockaddr_in, client: UInt32) {
        emitCIV(isFrame: true, to: address) { sequence in
            try? IcomLANPacket.civ(
                frame: frame, reply: 0xc0, sendSequence: 0, sequence: sequence, localID: Self.serverID, remoteID: client)
        }
    }

    private func sendIdleIfDue() {
        lock.lock()
        let due = sendsIdles && civPeer != nil && Date().timeIntervalSince(lastIdle) >= 0.03
        let peer = civPeer, client = civClientID
        if due { lastIdle = Date() }
        lock.unlock()
        guard due, let peer else { return }
        emitCIV(isFrame: false, to: peer) { sequence in
            IcomLANPacket.control(.idle, sequence: sequence, localID: Self.serverID, remoteID: client)
        }
    }

    /// Numbers, stores and sends one CI-V stream packet. Only frames are
    /// dropped, duplicated or held back; idles carry the gap to the client.
    private func emitCIV(isFrame: Bool, to address: sockaddr_in, build: (UInt16) -> [UInt8]?) {
        lock.lock()
        let sequence = civSequence
        civSequence &+= 1
        var outgoing: [[UInt8]] = []
        if let packet = build(sequence) {
            civSent[sequence] = packet
            if isFrame && _dropNextFrames > 0 {
                _dropNextFrames -= 1
            } else if isFrame && _reorderNext && heldPacket == nil {
                heldPacket = packet
                _reorderNext = false
            } else {
                outgoing = [packet]
                if let held = heldPacket { outgoing.append(held); heldPacket = nil }
                if isFrame && _duplicateFrames { outgoing = outgoing.flatMap { [$0, $0] } }
            }
        }
        lock.unlock()
        for packet in outgoing { send(packet, on: civFD, to: address) }
    }

    /// Moves the radio's CI-V numbering, as a restarted radio or a long outage would.
    func shiftCIVSequence(by delta: Int) {
        lock.lock(); civSequence = UInt16(truncatingIfNeeded: Int(civSequence) + delta); lock.unlock()
    }

    /// Asks the client to send these CI-V sequences again, as the radio does after a loss.
    func requestClientRetransmit(_ sequences: [UInt16]) {
        lock.lock(); let peer = civPeer; let client = civClientID; lock.unlock()
        guard let peer, let packet = try? IcomLANPacket.retransmitRequest(
            sequences: sequences, localID: Self.serverID, remoteID: client) else { return }
        send(packet, on: civFD, to: peer)
    }

    /// Sends a range-form retransmit request with the given `[first, last]`
    /// entries, as a malformed or spoofed packet might.
    func requestClientRetransmit(ranges: [(UInt16, UInt16)]) {
        lock.lock(); let peer = civPeer; let client = civClientID; lock.unlock()
        guard let peer, var packet = try? IcomLANPacket.retransmitRequest(
            sequences: ranges.map(\.0) + (ranges.count == 1 ? [0] : []),
            localID: Self.serverID, remoteID: client) else { return }
        packet = Array(packet.prefix(0x10 + ranges.count * 4))
        packet.putLE16(UInt16(packet.count), at: 0)
        for (index, range) in ranges.enumerated() {
            packet.putLE16(range.0, at: 0x10 + index * 4)
            packet.putLE16(range.1, at: 0x10 + index * 4 + 2)
        }
        send(packet, on: civFD, to: peer)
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
        lock.lock(); let peer = civPeer; let client = civClientID; lock.unlock()
        guard let peer else { return }
        sendCIV(frame, to: peer, client: client)
    }

    /// A packet of the previous client's stream: a NAK numbered `sequence`,
    /// addressed to that client. Taken as ours, it would be the reply to our
    /// first command.
    private func previousStreamPacket(_ sequence: UInt16) -> [UInt8]? {
        try? IcomLANPacket.civ(
            frame: [0xfe, 0xfe, 0xe0, 0xa2, 0xfa, 0xfd], reply: 0xc0, sendSequence: 0, sequence: sequence,
            localID: Self.serverID, remoteID: Self.previousClientID)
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
            return [[0xfe, 0xfe, controller, radioAddress, 0x03] + bcdFrequency() + [0xfd]]
        case 0x25 where frame.count == 7:
            // Read the selected (00) or unselected (01) VFO's frequency (IC-9700, IC-7610, ...).
            return [[0xfe, 0xfe, controller, radioAddress, 0x25, frame[5]] + bcdFrequency() + [0xfd]]
        case 0x25 where frame.count >= 12:
            frequencyHz = Self.decodeBCDFrequency(frame[6..<11])
            return [ack]
        case 0x05:
            var value: UInt64 = 0
            for byte in frame[5..<10].reversed() { value = value * 100 + UInt64(byte >> 4) * 10 + UInt64(byte & 0x0f) }
            frequencyHz = value
            return [ack]
        default:
            return [ack]
        }
    }

    /// The frequency as five little-endian BCD bytes.
    private func bcdFrequency() -> [UInt8] {
        var digits: [UInt8] = []
        var remaining = frequencyHz
        for _ in 0..<5 {
            let low = UInt8(remaining % 10); remaining /= 10
            let high = UInt8(remaining % 10); remaining /= 10
            digits.append(low | high << 4)
        }
        return digits
    }

    private static func decodeBCDFrequency(_ bytes: ArraySlice<UInt8>) -> UInt64 {
        var value: UInt64 = 0
        for byte in bytes.reversed() { value = value * 100 + UInt64(byte >> 4) * 10 + UInt64(byte & 0x0f) }
        return value
    }
}
