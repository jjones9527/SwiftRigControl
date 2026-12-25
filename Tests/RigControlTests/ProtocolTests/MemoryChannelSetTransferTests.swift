import Foundation
import Testing
@testable import RigControl

/// `RigController.exportMemoryChannels` / `importMemoryChannels` against the
/// dummy radio and an IC-7600 (`1A 00` records) on `MockSerialTransport`:
/// empty-channel handling, failure policies, error propagation, capability
/// gating before I/O, and cancellation between channels.
@Suite struct MemoryChannelSetTransferTests {

    // MARK: - Fixtures

    static let ft8 = MemoryChannel(number: 1, frequency: 14_074_000, mode: .dataUSB, name: "20m FT8")
    static let cw = MemoryChannel(number: 2, frequency: 7_030_000, mode: .cw)
    static let rpt = MemoryChannel(number: 5, frequency: 146_940_000, mode: .fm, toneFrequency: 88.5,
                                   duplexOffset: -600_000)

    private func dummy() async throws -> (RigController, DummyCATProtocol) {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? DummyCATProtocol)
        return (rig, proto)
    }

    private func ic7600() async throws -> (RigController, IcomCIVProtocol, MockSerialTransport) {
        let rig = try RigController(radio: .Icom.ic7600(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        return (rig, proto, mock)
    }

    static let ack = Data([0xFE, 0xFE, 0xE0, 0x7A, 0xFB, 0xFD])
    static let nak = Data([0xFE, 0xFE, 0xE0, 0x7A, 0xFA, 0xFD])

    /// `1A 00` read of IC-7600 channel `n` (0...99).
    static func readQuery(_ n: Int) -> Data {
        Data([0xFE, 0xFE, 0x7A, 0xE0, 0x1A, 0x00, 0x00, UInt8((n / 10) << 4 | n % 10), 0xFD])
    }

    /// The IC-7600's `1A 00` write frame for `channel`.
    static func writeFrame(_ channel: MemoryChannel, _ proto: IcomCIVProtocol) async throws -> Data {
        let record = try await proto.memoryContentRecord(channel, layout: .ic7600)
        return Data([0xFE, 0xFE, 0x7A, 0xE0, 0x1A, 0x00] + record + [0xFD])
    }

    /// Collects progress callbacks across the `@Sendable` boundary.
    final class ProgressLog: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [MemoryTransferProgress] = []
        func append(_ p: MemoryTransferProgress) { lock.withLock { items.append(p) } }
        var all: [MemoryTransferProgress] { lock.withLock { items } }
    }

    // MARK: - Dummy radio

    @Test func dummyImportThenExportRoundTrips() async throws {
        let (rig, _) = try await dummy()
        let set = MemoryChannelSet([Self.ft8, Self.cw, Self.rpt])
        let log = ProgressLog()

        let imported = try await rig.importMemoryChannels(set) { log.append($0) }
        #expect(imported.written == [1, 2, 5])
        #expect(imported.isComplete)
        #expect(!imported.wasCancelled)
        #expect(log.all.map(\.channel) == [1, 2, 5])
        #expect(log.all.last == MemoryTransferProgress(completed: 3, total: 3, channel: 5))

        let exported = try await rig.exportMemoryChannels(1...6)
        #expect(exported.channelSet == MemoryChannelSet([Self.ft8, Self.cw, Self.rpt], radioName: "Dummy Dummy"))
        #expect(exported.skipped.map(\.number) == [3, 4, 6])
        #expect(!exported.wasCancelled)
        for failure in exported.skipped {
            guard case RigError.commandFailed? = failure.error as? RigError else {
                Issue.record("\(failure.error)"); continue
            }
        }
        #expect(exported.channelSet.diff(to: set).isEmpty)
    }

    @Test func importLeavesUnlistedChannelsUnlessAskedToClear() async throws {
        let (rig, _) = try await dummy()
        let old = MemoryChannel(number: 3, frequency: 3_573_000, mode: .usb)
        let far = MemoryChannel(number: 50, frequency: 50_313_000, mode: .usb)
        try await rig.setMemoryChannel(old)
        try await rig.setMemoryChannel(far)

        _ = try await rig.importMemoryChannels(MemoryChannelSet([Self.ft8]))
        #expect(try await rig.getMemoryChannel(3) == old)

        let report = try await rig.importMemoryChannels(
            MemoryChannelSet([Self.ft8, Self.cw]),
            options: MemoryImportOptions(clearingUnlistedChannels: 1...10))
        #expect(report.written == [1, 2])
        #expect(report.cleared == [3, 4, 5, 6, 7, 8, 9, 10])
        #expect(report.isComplete)
        await #expect(throws: RigError.self) { _ = try await rig.getMemoryChannel(3) }
        #expect(try await rig.getMemoryChannel(50) == far)
    }

    @Test func dummyTransportFailureIsThrownNotReported() async throws {
        let (rig, proto) = try await dummy()
        await proto.simulateFailure(.timeout)
        await #expect(throws: RigError.timeout) { _ = try await rig.exportMemoryChannels(1...3) }
        await #expect(throws: RigError.timeout) {
            _ = try await rig.importMemoryChannels(MemoryChannelSet([Self.ft8]))
        }
    }

    @Test func notConnectedIsThrown() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        await #expect(throws: RigError.notConnected) { _ = try await rig.exportMemoryChannels(1...3) }
        await #expect(throws: RigError.notConnected) {
            _ = try await rig.importMemoryChannels(MemoryChannelSet([Self.ft8]))
        }
    }

    // MARK: - IC-7600 (1A 00)

    @Test func ic7600ExportSkipsBlankAndRefusedChannels() async throws {
        let (rig, _, mock) = try await ic7600()
        await mock.setResponse(for: Self.readQuery(1), response: Data(IcomMemoryChannelTests.channel1Reply))
        await mock.setResponse(for: Self.readQuery(2),
                               response: Data([0xFE, 0xFE, 0xE0, 0x7A, 0x1A, 0x00, 0x00, 0x02, 0xFF, 0xFD]))
        await mock.setResponse(for: Self.readQuery(3), response: Self.nak)

        let report = try await rig.exportMemoryChannels(1...3)

        #expect(await mock.recordedWrites == [Self.readQuery(1), Self.readQuery(2), Self.readQuery(3)])
        #expect(report.channelSet.numbers == [1])
        #expect(report.channelSet[1]?.name == "VE3ORF Rx")
        #expect(report.channelSet[1]?.frequency == 53_090_000)
        #expect(report.channelSet.radioName == "Icom IC-7600")
        #expect(report.skipped.map(\.number) == [2, 3])
    }

    @Test func ic7600ExportThrowsATimeout() async throws {
        let (rig, _, mock) = try await ic7600()
        await mock.setResponse(for: Self.readQuery(1), response: Data(IcomMemoryChannelTests.channel1Reply))
        await mock.setShouldThrowOnRead(true)
        await #expect(throws: RigError.self) { _ = try await rig.exportMemoryChannels(1...3) }
    }

    @Test func ic7600ExportThrowsAReplyForAnotherChannel() async throws {
        let (rig, _, mock) = try await ic7600()
        var other = IcomMemoryChannelTests.channel1Reply
        other[7] = 0x02
        await mock.setResponse(for: Self.readQuery(1), response: Data(other))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.exportMemoryChannels(1...3) }
    }

    @Test func ic7600ImportStopsAtTheFirstFailureByDefault() async throws {
        let (rig, proto, mock) = try await ic7600()
        let channels = [Self.ft8, Self.cw, MemoryChannel(number: 3, frequency: 3_573_000, mode: .usb)]
        let frames = try await channels.asyncMap { try await Self.writeFrame($0, proto) }
        await mock.setResponse(for: frames[0], response: Self.ack)
        await mock.setResponse(for: frames[1], response: Self.nak)
        await mock.setResponse(for: frames[2], response: Self.ack)

        let report = try await rig.importMemoryChannels(MemoryChannelSet(channels))

        #expect(await mock.recordedWrites == [frames[0], frames[1]])
        #expect(report.written == [1])
        #expect(report.failed.map(\.number) == [2])
        #expect(report.skipped == [3])
        #expect(!report.isComplete)
    }

    @Test func ic7600ImportContinuesAndReports() async throws {
        let (rig, proto, mock) = try await ic7600()
        // Channel 4 is out of the IC-7600's range: refused before any I/O.
        let outOfBand = MemoryChannel(number: 4, frequency: 2_000_000_000, mode: .usb)
        let channels = [Self.ft8, Self.cw, MemoryChannel(number: 3, frequency: 3_573_000, mode: .usb)]
        let frames = try await channels.asyncMap { try await Self.writeFrame($0, proto) }
        await mock.setResponse(for: frames[0], response: Self.ack)
        await mock.setResponse(for: frames[1], response: Self.nak)
        await mock.setResponse(for: frames[2], response: Self.ack)
        let log = ProgressLog()

        let report = try await rig.importMemoryChannels(
            MemoryChannelSet(channels + [outOfBand]),
            options: MemoryImportOptions(onFailure: .continueAndReport)) { log.append($0) }

        #expect(await mock.recordedWrites == frames)
        #expect(report.written == [1, 3])
        #expect(report.failed.map(\.number) == [2, 4])
        #expect(report.skipped.isEmpty)
        #expect(log.all.map(\.completed) == [1, 2, 3, 4])
        guard case RigError.frequencyOutOfRange? = report.failed[1].error as? RigError else {
            Issue.record("\(report.failed[1].error)"); return
        }
    }

    /// Clearing is skipped once a write has failed, even when continuing.
    @Test func noClearingAfterAFailedWrite() async throws {
        let (rig, proto, mock) = try await ic7600()
        let frame = try await Self.writeFrame(Self.ft8, proto)
        await mock.setResponse(for: frame, response: Self.nak)

        let report = try await rig.importMemoryChannels(
            MemoryChannelSet([Self.ft8]),
            options: MemoryImportOptions(onFailure: .continueAndReport, clearingUnlistedChannels: 1...3))

        #expect(await mock.recordedWrites == [frame])
        #expect(report.failed.map(\.number) == [1])
        #expect(report.cleared.isEmpty)
        #expect(report.skipped == [2, 3])
    }

    @Test func ic7600ImportThrowsATransportError() async throws {
        let (rig, _, mock) = try await ic7600()
        await mock.setShouldThrowOnWrite(true)
        await #expect(throws: RigError.self) {
            _ = try await rig.importMemoryChannels(MemoryChannelSet([Self.ft8, Self.cw]),
                                                   options: MemoryImportOptions(onFailure: .continueAndReport))
        }
    }

    // MARK: - Gating before I/O

    /// The TS-590SG and FTX-1 have no content read or write here (Hamlib has no
    /// `get_channel` for the TS-590SG; the FTX-1's cannot report an empty
    /// channel). Elecraft reports no access either; its K2 handshake makes a
    /// mock connect long, so `ElecraftMemoryChannelTests` covers it.
    @Test(arguments: [RadioDefinition.Kenwood.ts590SG, RadioDefinition.Yaesu.ftx1])
    func backendsWithoutContentAccessAreRefusedBeforeIO(_ radio: RadioDefinition) async throws {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()

        await #expect(throws: RigError.self) { _ = try await rig.exportMemoryChannels(1...3) }
        await #expect(throws: RigError.self) {
            _ = try await rig.importMemoryChannels(MemoryChannelSet([Self.ft8]))
        }
        #expect(await mock.recordedWrites.isEmpty)
        do {
            _ = try await rig.exportMemoryChannels(1...3)
        } catch RigError.unsupportedOperation {
        } catch {
            Issue.record("expected unsupportedOperation, got \(error)")
        }
    }

    @Test func radioWithoutReachableMemoryIsRefused() async throws {
        let rig = try RigController(radio: .Icom.icR6(), connection: .mock)
        try await rig.connect()
        do {
            _ = try await rig.exportMemoryChannels(1...3)
            Issue.record("export should have thrown")
        } catch RigError.unsupportedOperation {
        }
    }

    /// The IC-7100 stores frequency and mode only: a named channel is refused
    /// (before I/O) and reported, the plain one is written through the VFO.
    @Test func ic7100RefusesFieldsItCannotStore() async throws {
        let rig = try RigController(radio: .Icom.ic7100(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()

        let report = try await rig.importMemoryChannels(MemoryChannelSet([Self.ft8]))
        #expect(report.failed.map(\.number) == [1])
        #expect(await mock.recordedWrites.isEmpty)
        guard case RigError.unsupportedOperation? = report.failed.first?.error as? RigError else {
            Issue.record("\(String(describing: report.failed.first?.error))"); return
        }
    }

    // MARK: - Cancellation

    @Test func exportStopsBetweenChannelsWhenCancelled() async throws {
        let (rig, _) = try await dummy()
        for n in 1...5 { try await rig.setMemoryChannel(MemoryChannel(number: n, frequency: 7_000_000, mode: .cw)) }

        let report = try await Task {
            try await rig.exportMemoryChannels(1...5) { progress in
                if progress.completed == 2 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }.value

        #expect(report.channelSet.numbers == [1, 2])
        #expect(report.notVisited == [3, 4, 5])
        #expect(report.wasCancelled)
    }

    @Test func importStopsBetweenChannelsWhenCancelled() async throws {
        let (rig, _) = try await dummy()
        let set = MemoryChannelSet((1...5).map { MemoryChannel(number: $0, frequency: 7_000_000, mode: .cw) })

        let report = try await Task {
            try await rig.importMemoryChannels(set, options: MemoryImportOptions(clearingUnlistedChannels: 1...8)) {
                if $0.completed == 3 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }.value

        #expect(report.written == [1, 2, 3])
        #expect(report.skipped == [4, 5, 6, 7, 8])
        #expect(report.failed.isEmpty)
        #expect(report.wasCancelled)
        #expect(!report.isComplete)
        await #expect(throws: RigError.self) { _ = try await rig.getMemoryChannel(4) }
    }

    @Test func alreadyCancelledTaskDoesNothing() async throws {
        let (rig, _) = try await dummy()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await rig.importMemoryChannels(MemoryChannelSet([Self.ft8, Self.cw]))
        }
        let report = try await task.value
        #expect(report.written.isEmpty)
        #expect(report.skipped == [1, 2])
        #expect(report.wasCancelled)
    }

    // MARK: - Progress value

    @Test func fractionCompleted() {
        #expect(MemoryTransferProgress(completed: 1, total: 4, channel: 1).fractionCompleted == 0.25)
        #expect(MemoryTransferProgress(completed: 0, total: 0, channel: 0).fractionCompleted == 1)
    }
}

private extension Array {
    func asyncMap<T>(_ transform: (Element) async throws -> T) async rethrows -> [T] {
        var result: [T] = []
        for element in self { result.append(try await transform(element)) }
        return result
    }
}
