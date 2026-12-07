import Foundation
@testable import RigControl

/// A transport whose scripted replies arrive after a delay and that records the
/// timeout each read was given. Models a K4 that answers late.
actor ScriptedDelayTransport: SerialTransport {
    private var replies: [(delay: TimeInterval, data: Data)] = []
    private(set) var readTimeouts: [TimeInterval] = []
    private(set) var writes: [String] = []
    private var opened = false
    /// What a read returns once the script runs out; `nil` makes it time out.
    private var unscripted: Data? = Data("ID017;".utf8)

    func setUnscripted(_ reply: Data?) { unscripted = reply }

    func script(_ items: [(TimeInterval, Data)]) {
        replies = items.map { (delay: $0.0, data: $0.1) }
        readTimeouts = []
    }

    func open() async throws { opened = true }
    func close() async { opened = false }
    var isOpen: Bool { opened }
    func write(_ data: Data) async throws { writes.append(String(decoding: data, as: UTF8.self)) }
    func flush() async throws {}
    func setDTR(_ enabled: Bool) async throws {}
    func setRTS(_ enabled: Bool) async throws {}

    func read(timeout: TimeInterval) async throws -> Data {
        readTimeouts.append(timeout)
        // Unscripted reads (a K4 connecting) answer at once, or time out.
        guard !replies.isEmpty else {
            guard let unscripted else { throw RigError.timeout }
            return unscripted
        }
        let next = replies[0]
        if next.delay > timeout {
            // The reply is still on its way: wait out this read and keep what is left.
            replies[0].delay -= timeout
            try await Task.sleep(for: .seconds(timeout))
            throw RigError.timeout
        }
        replies.removeFirst()
        try await Task.sleep(for: .seconds(next.delay))
        return next.data
    }

    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        try await read(timeout: timeout)
    }
}
