import Foundation
import Testing
@testable import RigControl

/// `exportMemoryChannels` skips a channel whose read throws
/// `unsupportedOperation` (it holds something the library cannot read or
/// represent) and reports it, instead of aborting (owner decision
/// 2026-12-28). Link and reply errors still abort.
@Suite struct MemoryExportUnreadableChannelTests {

    /// FT-991A `MT` records: 145.5 MHz FM, memory, tone 00, shift +; P8 is
    /// the digit before the tone number (YaesuChannelDCSReadTests).
    private static let p8DCS = "MT005145500000+0000004130010"
    private static let p8None = "MT004145500000+0000004100010"

    private func ft991A() async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: .Yaesu.ft991A, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0670;".utf8))
        return (rig, mock)
    }

    private func reply(_ mock: MockSerialTransport, _ command: String, _ response: String) async {
        await mock.setResponse(for: Data("\(command);".utf8), response: Data("\(response);".utf8))
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
    }

    @Test func newcatP8DCSChannelIsSkippedAndReported() async throws {
        let (rig, mock) = try await ft991A()
        await reply(mock, "MT004", Self.p8None)
        await reply(mock, "MT005", Self.p8DCS)
        await reply(mock, "MT006", "?")

        let export = try await rig.exportMemoryChannels(4...6)

        #expect(await writes(mock) == ["MT004;", "MT005;", "MT006;"])
        #expect(export.channelSet.numbers == [4])
        #expect(export.skipped.map(\.number) == [5, 6])
        #expect(export.unreadable.map(\.number) == [5])
        guard case RigError.unsupportedOperation(let message)? = export.unreadable.first?.error as? RigError else {
            Issue.record("expected unsupportedOperation"); return
        }
        #expect(message.contains("tone mode 3"))
        guard case RigError.commandFailed? = export.skipped.last?.error as? RigError else {
            Issue.record("expected commandFailed for the empty channel"); return
        }
        #expect(!export.wasCancelled)
    }

    @Test func progressCountsTheSkippedChannel() async throws {
        let (rig, mock) = try await ft991A()
        await reply(mock, "MT004", Self.p8None)
        await reply(mock, "MT005", Self.p8DCS)
        let log = ChannelLog()

        _ = try await rig.exportMemoryChannels(4...5) { log.append($0.channel) }

        #expect(log.all == [4, 5])
    }

    @Test func aTimeoutStillAborts() async throws {
        let (rig, mock) = try await ft991A()
        await mock.setShouldThrowOnRead(true)

        await #expect(throws: RigError.timeout) { _ = try await rig.exportMemoryChannels(5...6) }
    }

    @Test func aGarbledReplyAfterASkippedChannelStillAborts() async throws {
        let (rig, mock) = try await ft991A()
        await reply(mock, "MT005", Self.p8DCS)
        await reply(mock, "MT006", "MT006XYZ")

        await #expect(throws: RigError.invalidResponse) { _ = try await rig.exportMemoryChannels(5...6) }
    }

    @Test func notConnectedIsStillThrown() async throws {
        let rig = try RigController(radio: .Yaesu.ft991A, connection: .mock)
        await #expect(throws: RigError.notConnected) { _ = try await rig.exportMemoryChannels(5...6) }
    }

    @Test func emptyChannelsAreNotUnreadable() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let export = try await rig.exportMemoryChannels(1...2)
        #expect(export.skipped.map(\.number) == [1, 2])
        #expect(export.unreadable.isEmpty)
    }

    /// Collects channel numbers across the `@Sendable` progress boundary.
    final class ChannelLog: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [Int] = []
        func append(_ channel: Int) { lock.withLock { items.append(channel) } }
        var all: [Int] { lock.withLock { items } }
    }
}
