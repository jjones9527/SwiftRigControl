import Foundation
import Testing
@testable import RigControl

/// While the Icom idle reader runs, a command reads its reply in chunks
/// (`nextIncomingFrame`). A task stalled past the deadline between chunks
/// takes the rest of a reply that has already arrived instead of timing out
/// and leaving it for the next command (the clock-before-buffer flaw fixed in
/// `IOKitSerialPort`).
@Suite struct IcomChunkedReadDeadlineTests {
    /// Hands out its chunks one per read; the first read stalls past the
    /// caller's whole timeout, as a loaded runner or a paused task can.
    private actor StallingTransport: SerialTransport {
        var isOpen = true
        private var chunks: [[UInt8]]
        private var stall: Duration?
        init(chunks: [[UInt8]], stall: Duration?) { self.chunks = chunks; self.stall = stall }
        func open() {}
        func close() {}
        func flush() {}
        func setDTR(_ enabled: Bool) {}
        func setRTS(_ enabled: Bool) {}
        func write(_ data: Data) {}
        func read(timeout: TimeInterval) async throws -> Data {
            if let stall { self.stall = nil; try? await Task.sleep(for: stall) }
            guard !chunks.isEmpty else { throw RigError.timeout }
            return Data(chunks.removeFirst())
        }
        func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
            throw RigError.invalidResponse
        }
        var unread: Int { chunks.count }
    }

    private static let reply: [UInt8] = [0xfe, 0xfe, 0xe0, 0x94, 0x03, 0x00, 0x00, 0x14, 0x45, 0x00, 0xfd]

    private func protocolReading(_ transport: StallingTransport) async -> IcomCIVProtocol {
        let proto = IcomCIVProtocol(
            transport: transport, civAddress: 0x94, radioModel: .ic7300,
            commandSet: StandardIcomCommandSet.ic7300, capabilities: RadioCapabilitiesDatabase.Icom.ic7300)
        await proto.setResponseTimeout(0.05)
        await proto.markIdleReaderClientForTesting()
        return proto
    }

    @Test func theRestOfAReplyThatArrivedDuringAStallIsTaken() async throws {
        let transport = StallingTransport(
            chunks: [Array(Self.reply[..<4]), Array(Self.reply[4..<8]), Array(Self.reply[8...])],
            stall: .milliseconds(300))
        let proto = await protocolReading(transport)
        let frame = try await proto.nextIncomingFrame()
        #expect(Array(frame) == Self.reply)
        #expect(await transport.unread == 0)
    }

    @Test func aReplyStillMissingItsEndTimesOut() async throws {
        let transport = StallingTransport(
            chunks: [Array(Self.reply[..<4]), Array(Self.reply[4..<8])], stall: .milliseconds(300))
        let proto = await protocolReading(transport)
        await #expect(throws: RigError.timeout) { _ = try await proto.nextIncomingFrame() }
    }
}

extension IcomCIVProtocol {
    /// Makes commands read in chunks as they do while the idle reader runs,
    /// without starting the reader task.
    func markIdleReaderClientForTesting() {
        asyncReception.clients.insert(.unsolicitedUpdates)
    }
}
