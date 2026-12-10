import Foundation
@testable import RigControl

/// A byte-stream stand-in for an Icom radio on a USB CI-V port with
/// "CI-V USB Echo Back" on, as the IC-9700 was on the bench 2026-12-09.
///
/// Every write is echoed, then answered, into one FIFO that reads drain up to
/// the terminator, as the kernel's serial buffer does. Unlike
/// `MockSerialTransport` (one canned reply per read, keyed by the last
/// write), a frame the library does not read stays queued and is returned to
/// the next read, so request/reply pairing mistakes show up as they would on
/// the radio. `wire` logs both directions.
actor EchoingCIVRadio: SerialTransport {
    let address: UInt8
    private var buffer: [UInt8] = []
    private var opened = false
    private(set) var wire: [(sent: Bool, bytes: [UInt8])] = []

    // Radio state the default responder keeps.
    var ptt = false
    var frequencyHz: UInt64 = 145_500_000
    var modeCode: UInt8 = 0x05   // FM
    var filter: UInt8 = 0x01
    var powerRaw: UInt16 = 128

    /// Frames the radio sends after its answer to a command, before it reads
    /// the next one (e.g. transceive broadcasts).
    var unsolicitedAfter: ([UInt8], EchoingCIVRadio) -> [[UInt8]] = { _, _ in [] }

    /// Answers a command body (bytes between the addresses and `FD`) in place
    /// of the default responder; `nil` falls through to it.
    var responder: ([UInt8], EchoingCIVRadio) -> [[UInt8]]? = { _, _ in nil }

    init(address: UInt8 = 0xA2) { self.address = address }

    func setResponder(_ body: @escaping @Sendable ([UInt8], EchoingCIVRadio) -> [[UInt8]]?) {
        responder = body
    }

    func setUnsolicitedAfter(_ body: @escaping @Sendable ([UInt8], EchoingCIVRadio) -> [[UInt8]]) {
        unsolicitedAfter = body
    }

    func open() async throws { opened = true }
    func close() async { opened = false }
    var isOpen: Bool { opened }
    func flush() async throws { buffer.removeAll() }
    func setDTR(_ enabled: Bool) async throws {}
    func setRTS(_ enabled: Bool) async throws {}

    func write(_ data: Data) async throws {
        let frame = [UInt8](data)
        wire.append((true, frame))
        buffer += frame   // USB echo back
        for reply in answer(frame) + unsolicitedAfter(frame, self) {
            buffer += reply
        }
    }

    func read(timeout: TimeInterval) async throws -> Data {
        try await readUntil(terminator: 0xFD, timeout: timeout)
    }

    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        guard let end = buffer.firstIndex(of: terminator) else { throw RigError.timeout }
        let frame = Array(buffer[...end])
        buffer.removeFirst(end + 1)
        wire.append((false, frame))
        return Data(frame)
    }

    /// Bytes still queued for the controller.
    var pending: [UInt8] { buffer }

    nonisolated func reply(_ body: [UInt8]) -> [UInt8] { [0xFE, 0xFE, 0xE0, address] + body + [0xFD] }
    nonisolated var ack: [UInt8] { reply([0xFB]) }
    nonisolated var nak: [UInt8] { reply([0xFA]) }

    private func answer(_ frame: [UInt8]) -> [[UInt8]] {
        guard frame.count >= 6, frame[2] == address else { return [] }
        let body = Array(frame[4..<(frame.count - 1)])
        if let custom = responder(body, self) { return custom }
        switch (body.first, body.count) {
        case (0x03, 1):
            return [reply([0x03] + BCDEncoding.encodeFrequency(frequencyHz))]
        case (0x04, 1):
            return [reply([0x04, modeCode, filter])]
        case (0x06, _) where body.count >= 2:
            modeCode = body[1]
            if body.count >= 3 { filter = body[2] }
            return [ack]
        case (0x05, _), (0x07, _):
            return [ack]
        // Selected-VFO frequency and mode (`25 00`, `26 00`), which the
        // library uses for the IC-9700's VFO A. One band, one VFO.
        case (0x25, 2) where body[1] == 0x00:
            return [reply([0x25, 0x00] + BCDEncoding.encodeFrequency(frequencyHz))]
        case (0x25, 7) where body[1] == 0x00:
            frequencyHz = (try? BCDEncoding.decodeFrequency(Array(body.dropFirst(2)))) ?? frequencyHz
            return [ack]
        case (0x26, 2) where body[1] == 0x00:
            return [reply([0x26, 0x00, modeCode, 0x00, filter])]
        case (0x26, 5) where body[1] == 0x00:
            modeCode = body[2]
            filter = body[4]
            return [ack]
        case (0x14, 2) where body[1] == 0x0A:
            return [reply([0x14, 0x0A] + BCDEncoding.encodePower(Int(powerRaw)))]
        case (0x14, 4) where body[1] == 0x0A:
            return [ack]
        case (0x1C, 2) where body[1] == 0x00:
            return [reply([0x1C, 0x00, ptt ? 0x01 : 0x00])]
        case (0x1C, 3) where body[1] == 0x00:
            ptt = body[2] == 0x01
            return [ack]
        case (0x1A, 2) where body[1] == 0x06:
            return [reply([0x1A, 0x06, 0x00, 0x00])]
        case (0x1A, _) where body.count > 2 && body[1] == 0x06:
            return [ack]
        default:
            return [nak]
        }
    }
}
