import Foundation
import Testing
@testable import RigControl

@Suite struct ReceiverSettingsTransactionTests {
    @Test(arguments: [false, true])
    func packedSettingRetainsOwnershipThroughWriteAndRejection(reject: Bool) async throws {
        let transport = ReceiverSettingsCollisionTransport(reject: reject)
        let radio = THD72Protocol(transport: transport, capabilities: .full, family: .thd74)
        try await radio.connect()
        let setter = Task { try await radio.setReceiverSetting(.repeaterOffset, value: 5000000, vfo: .a) }
        // Sleeps rather than yields, with a wide window: yield-spinning waits in
        // parallel starved CI's small runner past 2 s (2026-12-10).
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while await !transport.isPaused && ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(1)) }
        let paused = await transport.isPaused
        let status = Task { try await radio.getDCD(vfo: .a) }
        while await radio.transactionGate.waitingCount == 0 && ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(1)) }
        let queued = await radio.transactionGate.waitingCount > 0
        let pendingWrites = await transport.writes
        await transport.resume()
        #expect(paused && queued)
        #expect(pendingWrites == ["FO 0\r"])
        if reject { await #expect(throws: RigError.self) { try await setter.value } }
        else { try await setter.value }
        #expect(try await status.value)
        let writes = await transport.writes
        #expect(writes.count == 3)
        #expect(writes[1].hasPrefix("FO 0,0145500000,0005000000,"))
        #expect(writes[2] == "BY 0\r")
    }
}

private actor ReceiverSettingsCollisionTransport: SerialTransport {
    var isOpen = false
    var writes: [String] = []
    var isPaused: Bool { continuation != nil }
    private var continuation: CheckedContinuation<Void, Never>?
    private var didPause = false
    private let reject: Bool
    init(reject: Bool) { self.reject = reject }
    func open() { isOpen = true }
    func close() { isOpen = false }
    func flush() {}
    func setDTR(_ enabled: Bool) {}
    func setRTS(_ enabled: Bool) {}
    func write(_ data: Data) { writes.append(String(decoding: data, as: UTF8.self)) }
    func read(timeout: TimeInterval) async throws -> Data { try await readUntil(terminator: 13, timeout: timeout) }
    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        if !didPause {
            didPause = true
            await withCheckedContinuation { continuation = $0 }
        }
        guard let command = writes.last else { throw RigError.timeout }
        if command == "FO 0\r" {
            return Data("FO 0,0145500000,0000600000,1,1,0,0,1,1,1,1,0,0,0,08,08,000,0,CQCQCQ  ,0,00\r".utf8)
        }
        if command == "BY 0\r" { return Data("BY 0,1\r".utf8) }
        return Data((reject ? "?\r" : command).utf8)
    }
    func resume() { continuation?.resume(); continuation = nil }
}
