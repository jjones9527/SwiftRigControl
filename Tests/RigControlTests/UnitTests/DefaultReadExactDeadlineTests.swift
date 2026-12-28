import Foundation
import Testing
@testable import RigControl

/// The default `readExact` takes bytes that arrived while its task was
/// stalled past the deadline, instead of timing out and leaving a complete
/// reply for the next command.
@Suite struct DefaultReadExactDeadlineTests {
    /// Delivers its bytes one per read; the first read stalls past the
    /// caller's whole budget, as a loaded runner or a paused task can.
    private actor StallingTransport: SerialTransport {
        var isOpen = true
        private var bytes: [UInt8]
        private var stall: Duration?
        init(bytes: [UInt8], stall: Duration?) { self.bytes = bytes; self.stall = stall }
        func open() {}
        func close() {}
        func flush() {}
        func setDTR(_ enabled: Bool) {}
        func setRTS(_ enabled: Bool) {}
        func write(_ data: Data) {}
        func read(timeout: TimeInterval) async throws -> Data {
            if let stall { self.stall = nil; try? await Task.sleep(for: stall) }
            guard !bytes.isEmpty else { throw RigError.timeout }
            return Data([bytes.removeFirst()])
        }
        func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
            throw RigError.invalidResponse
        }
        var unread: Int { bytes.count }
    }

    @Test func aReplyThatArrivedDuringAStallIsTaken() async throws {
        let transport = StallingTransport(bytes: [1, 2, 3, 4, 5], stall: .milliseconds(300))
        let reply = try await transport.readExact(count: 5, timeout: 0.05)
        #expect(Array(reply) == [1, 2, 3, 4, 5])
        #expect(await transport.unread == 0)
    }

    @Test func aShortReplyStillTimesOut() async throws {
        let transport = StallingTransport(bytes: [1, 2], stall: .milliseconds(300))
        await #expect(throws: RigError.timeout) {
            _ = try await transport.readExact(count: 5, timeout: 0.05)
        }
    }
}
