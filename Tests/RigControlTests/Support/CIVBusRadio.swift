import Foundation
@testable import RigControl

/// A byte-stream Icom radio whose reads wait for data, for the idle reader.
///
/// `MockTransport` answers every read at once (an ACK by default) and
/// `EchoingCIVRadio` times out at once on an empty buffer; a background
/// reader on either would spin. Here a read waits until bytes arrive or its
/// timeout passes, like `IOKitSerialPort`, and `read(timeout:)` returns
/// everything buffered (several frames, or part of one), so frames that
/// straddle reads are exercised. Tests push unsolicited bytes with ``push(_:)``.
actor CIVBusRadio: SerialTransport {
    let address: UInt8
    var echoes: Bool
    private var buffer: [UInt8] = []
    private var opened = false
    private(set) var writes: [[UInt8]] = []
    private(set) var readCalls = 0
    private(set) var flushes = 0

    /// Answers a command body (bytes between the addresses and `FD`); the
    /// default answers ACK.
    private var responder: @Sendable ([UInt8]) -> [[UInt8]] = { _ in [] }
    private var useDefaultAck = true

    init(address: UInt8 = 0xA2, echoes: Bool = false) {
        self.address = address
        self.echoes = echoes
    }

    func setResponder(_ body: @escaping @Sendable ([UInt8]) -> [[UInt8]]) {
        responder = body
        useDefaultAck = false
    }

    func setEchoes(_ value: Bool) { echoes = value }

    /// Bytes the radio sends on its own.
    func push(_ bytes: [UInt8]) { buffer += bytes }

    var pending: [UInt8] { buffer }

    func open() async throws { opened = true }
    func close() async { opened = false }
    var isOpen: Bool { opened }
    func flush() async throws { flushes += 1; buffer.removeAll() }
    func setDTR(_ enabled: Bool) async throws {}
    func setRTS(_ enabled: Bool) async throws {}

    func write(_ data: Data) async throws {
        guard opened else { throw RigError.notConnected }
        let frame = [UInt8](data)
        writes.append(frame)
        if echoes { buffer += frame }
        guard frame.count >= 6, frame[2] == address else { return }
        let body = Array(frame[4..<(frame.count - 1)])
        let answers = useDefaultAck ? [[0xFB]] : responder(body)
        for answer in answers { buffer += reply(answer) }
    }

    func read(timeout: TimeInterval) async throws -> Data {
        readCalls += 1
        try await waitFor(timeout: timeout) { !$0.isEmpty }
        defer { buffer.removeAll() }
        return Data(buffer)
    }

    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        try await waitFor(timeout: timeout) { $0.contains(terminator) }
        let end = buffer.firstIndex(of: terminator)!
        let frame = Array(buffer[...end])
        buffer.removeFirst(end + 1)
        return Data(frame)
    }

    nonisolated func reply(_ body: [UInt8]) -> [UInt8] { [0xFE, 0xFE, 0xE0, address] + body + [0xFD] }
    nonisolated func broadcast(_ body: [UInt8]) -> [UInt8] { [0xFE, 0xFE, 0x00, address] + body + [0xFD] }

    private func waitFor(timeout: TimeInterval, _ ready: ([UInt8]) -> Bool) async throws {
        guard opened else { throw RigError.notConnected }
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(Int(timeout * 1000)))
        while !ready(buffer) {
            guard ContinuousClock.now < deadline else { throw RigError.timeout }
            try await Task.sleep(for: .milliseconds(1))
            guard opened else { throw RigError.notConnected }
        }
    }
}

/// Polls `condition` until it holds or `seconds` pass. CI is slow, so tests
/// wait for an outcome instead of sleeping a fixed time.
func pollUntil(within seconds: Double = 10, _ condition: () async -> Bool) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: .milliseconds(Int(seconds * 1000)))
    while ContinuousClock.now < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return await condition()
}
