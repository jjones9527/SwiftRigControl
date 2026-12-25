import Foundation
import Testing
@testable import RigControl

@Suite struct IcomTransactionTests {
    @Test func dataModeSequenceFinishesBeforeOrdinaryCommand() async throws {
        let (radio, transport) = try await makeRadio(pauseOn: [0x06, 0x01, 0x01])
        let results = try await race(radio, transport,
            first: { try await radio.setMode(.dataUSB, vfo: .a) },
            second: { try await radio.setPTT(false) })
        try results.0.get()
        try results.1.get()
        #expect(await transport.bodies == [
            [0x07, 0xD0], [0x06, 0x01, 0x01],
            [0x1A, 0x06, 0x01, 0x01], [0x1C, 0x00, 0x00]
        ])
    }

    @Test func modeReadKeepsDataFlagAndVendorHelperInSeparateTransactions() async throws {
        let (radio, transport) = try await makeRadio(pauseOn: [0x04])
        await transport.respond(to: [0x04], with: [[0x04, 0x01, 0x01]])
        await transport.respond(to: [0x1A, 0x06], with: [[0x1A, 0x06, 0x01, 0x01]])
        let results = try await race(radio, transport,
            first: { try await radio.getMode(vfo: .a) },
            second: { try await radio.setInnerPBTIC7600(50) })
        #expect(try results.0.get() == .dataUSB)
        try results.1.get()
        #expect(await transport.bodies == [
            [0x07, 0xD0], [0x04], [0x1A, 0x06], [0x14, 0x07, 0x00, 0x50]
        ])
    }

    @Test func filterReadModifyWriteRetainsOwnershipThroughNestedModeRead() async throws {
        let (radio, transport) = try await makeRadio(pauseOn: [0x04])
        await transport.respond(to: [0x04], with: [[0x04, 0x01, 0x01]])
        await transport.respond(to: [0x1A, 0x06], with: [[0x1A, 0x06, 0x00, 0x00]])
        let results = try await race(radio, transport,
            first: { try await radio.setIFFilter(.filter2) },
            second: { try await radio.setPTT(false) })
        try results.0.get()
        try results.1.get()
        #expect(await transport.bodies == [
            [0x07, 0xD0], [0x04], [0x1A, 0x06],
            [0x06, 0x01, 0x02], [0x1C, 0x00, 0x00]
        ])
    }

    @Test func frequencyWriteKeepsReceiverSelectionUntilAcknowledged() async throws {
        let (radio, transport) = try await makeRadio(pauseOn: [0x07, 0xD1])
        let results = try await race(radio, transport,
            first: { try await radio.setFrequency(14_074_000, vfo: .sub) },
            second: { try await radio.selectVFO(.main) })
        try results.0.get()
        try results.1.get()
        // The write selects Main back itself, then the explicit select runs.
        #expect(await transport.bodies == [
            [0x07, 0xD1], [0x05, 0x00, 0x40, 0x07, 0x14, 0x00], [0x07, 0xD0], [0x07, 0xD0]
        ])
    }

    @Test func antennaPreservationFinishesBeforeExplicitBridgeOptionChange() async throws {
        let (radio, transport) = try await makeRadio(pauseOn: [0x12])
        await transport.respond(to: [0x12], with: [[0x12, 0x00, 0x01]])
        let results = try await race(radio, transport,
            first: { try await radio.selectAntenna(2) },
            second: { try await radio.selectAntenna(1, rxOption: 0) })
        try results.0.get()
        try results.1.get()
        #expect(await transport.bodies == [[0x12], [0x12, 0x01, 0x01], [0x12, 0x00, 0x00]])
    }

    @Test func bridgeAntennaReadWaitsForDataModeSequence() async throws {
        let (radio, transport) = try await makeRadio(pauseOn: [0x06, 0x01, 0x01])
        await transport.respond(to: [0x12], with: [[0x12, 0x01, 0x01]])
        let results = try await race(radio, transport,
            first: { try await radio.setMode(.dataUSB, vfo: .a) },
            second: { try await radio.readAntenna() })
        try results.0.get()
        let routing = try results.1.get()
        #expect(routing.index == 2 && routing.option == 1)
        #expect(await transport.bodies == [
            [0x07, 0xD0], [0x06, 0x01, 0x01], [0x1A, 0x06, 0x01, 0x01], [0x12]
        ])
    }

    @Test func rejectedModeReleasesGateWithoutSendingDataFlag() async throws {
        let (radio, transport) = try await makeRadio(pauseOn: [0x06, 0x01, 0x01])
        await transport.respond(to: [0x06, 0x01, 0x01], with: [[0xFA]])
        let results = try await race(radio, transport,
            first: { try await radio.setMode(.dataUSB, vfo: .a) },
            second: { try await radio.setPTT(false) })
        #expect(throws: RigError.self) { try results.0.get() }
        try results.1.get()
        #expect(await transport.bodies == [
            [0x07, 0xD0], [0x06, 0x01, 0x01], [0x1C, 0x00, 0x00]
        ])
    }

    @Test func malformedAntennaReplyReleasesGateWithoutSettingAntenna() async throws {
        let (radio, transport) = try await makeRadio(pauseOn: [0x12])
        await transport.respond(to: [0x12], with: [[0x12, 0x00, 0x02]])
        let results = try await race(radio, transport,
            first: { try await radio.selectAntenna(2) },
            second: { try await radio.setPTT(false) })
        #expect(throws: RigError.self) { try results.0.get() }
        try results.1.get()
        #expect(await transport.bodies == [[0x12], [0x1C, 0x00, 0x00]])
    }

    @Test func cancelledQueuedCommandDoesNotWriteAndGateRemainsUsable() async throws {
        let (radio, transport) = try await makeRadio(pauseOn: [0x12])
        await transport.respond(to: [0x12], with: [[0x12, 0x00, 0x01]])
        let first = Task { try await radio.getAntenna() }
        try #require(await transport.waitForPausedRead())
        let second = Task { try await radio.setPTT(false) }
        let queued = await waitForQueue(radio)
        second.cancel()
        await transport.resumeRead()
        #expect(try await first.value == 1)
        await #expect(throws: CancellationError.self) { try await second.value }
        #expect(queued)
        #expect(await transport.bodies == [[0x12]])
        try await radio.setPTT(false)
        #expect(await transport.bodies == [[0x12], [0x1C, 0x00, 0x00]])
    }

    @Test func transportReadFailureReleasesGate() async throws {
        let (radio, transport) = try await makeRadio(pauseOn: [0x12])
        await transport.failRead(for: [0x12])
        let results = try await race(radio, transport,
            first: { try await radio.getAntenna() },
            second: { try await radio.setPTT(false) })
        #expect(throws: RigError.self) { try results.0.get() }
        try results.1.get()
        // A reply timeout is written again up to three times
        // (`icom_transaction`, IcomCIVProtocol+Exchange.swift).
        #expect(await transport.bodies == Array(repeating: [0x12], count: 4) + [[0x1C, 0x00, 0x00]])
    }

    @Test func reconnectWaitsForPendingReplyBeforeOpeningAndFlushing() async throws {
        let (radio, transport) = try await makeRadio(pauseOn: [0x12])
        await transport.respond(to: [0x12], with: [[0x12, 0x00, 0x01]])
        let results = try await race(radio, transport,
            first: { try await radio.getAntenna() },
            second: { try await radio.connect() })
        #expect(try results.0.get() == 1)
        try results.1.get()
        #expect(await transport.lifecycle == ["open", "flush", "open", "flush"])
    }

    @Test func disconnectWaitsForPendingReply() async throws {
        let (radio, transport) = try await makeRadio(pauseOn: [0x12])
        await transport.respond(to: [0x12], with: [[0x12, 0x00, 0x01]])
        let first = Task { try await radio.getAntenna() }
        try #require(await transport.waitForPausedRead())
        let disconnect = Task { await radio.disconnect() }
        let queued = await waitForQueue(radio)
        let openWhilePaused = await transport.isOpen
        await transport.resumeRead()
        #expect(try await first.value == 1)
        await disconnect.value
        #expect(queued && openWhilePaused)
        #expect(await !transport.isOpen)
    }

    private func makeRadio(pauseOn body: [UInt8]) async throws
        -> (IcomCIVProtocol, PausedCIVTransport) {
        let transport = PausedCIVTransport(address: 0x7A, pauseOn: body)
        let radio = try #require(
            RadioDefinition.Icom.ic7600().createProtocol(transport: transport) as? IcomCIVProtocol
        )
        try await radio.connect()
        // The IC-7600 reads `07 D2` at connect; the races start after it.
        await transport.clearBodies()
        return (radio, transport)
    }

    private func race<T: Sendable, U: Sendable>(
        _ radio: IcomCIVProtocol, _ transport: PausedCIVTransport,
        first: @escaping @Sendable () async throws -> T,
        second: @escaping @Sendable () async throws -> U
    ) async throws -> (Result<T, any Error>, Result<U, any Error>) {
        let operation = Task { try await first() }
        try #require(await transport.waitForPausedRead())
        let heldWrites = await transport.bodies
        let heldLifecycle = await transport.lifecycle
        let competing = Task { try await second() }
        let queued = await waitForQueue(radio)
        let whileQueued = await transport.bodies
        let lifecycleWhileQueued = await transport.lifecycle
        await transport.resumeRead()
        let results = await (operation.result, competing.result)
        #expect(queued)
        #expect(heldWrites == whileQueued)
        #expect(heldLifecycle == lifecycleWhileQueued)
        return results
    }

    private func waitForQueue(_ radio: IcomCIVProtocol) async -> Bool {
        // Sleeps rather than yields, with a wide window: dozens of yield-spinning
        // waits in parallel starved CI's small runner past 2 s (2026-12-10).
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < deadline {
            if await radio.transactionGate.waitingCount > 0 { return true }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return false
    }
}

/// Scripted CI-V replies with one read held to expose actor reentrancy.
private actor PausedCIVTransport: SerialTransport {
    var isOpen = false
    var bodies: [[UInt8]] = []
    var lifecycle: [String] = []
    private let address: UInt8
    private let pauseOn: [UInt8]
    private var responses: [Data: [[UInt8]]] = [:]
    private var paused: CheckedContinuation<Void, Never>?
    private var didPause = false
    private var failingRead: [UInt8]?

    init(address: UInt8, pauseOn: [UInt8]) {
        self.address = address
        self.pauseOn = pauseOn
    }
    func open() { isOpen = true; lifecycle.append("open") }
    func close() { isOpen = false; lifecycle.append("close") }
    func flush() { lifecycle.append("flush") }
    func setDTR(_ enabled: Bool) {}
    func setRTS(_ enabled: Bool) {}
    func write(_ data: Data) throws {
        guard isOpen else { throw RigError.notConnected }
        bodies.append(Array(data.dropFirst(4).dropLast()))
    }
    func clearBodies() { bodies.removeAll() }
    func respond(to body: [UInt8], with replies: [[UInt8]]) {
        responses[Data(body)] = replies
    }
    func failRead(for body: [UInt8]) { failingRead = body }
    func read(timeout: TimeInterval) async throws -> Data {
        try await readUntil(terminator: 0xFD, timeout: timeout)
    }
    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        let body = bodies.last ?? []
        if body == pauseOn, !didPause {
            didPause = true
            await withCheckedContinuation { paused = $0 }
        }
        guard isOpen else { throw RigError.notConnected }
        if body == failingRead { throw RigError.timeout }
        let key = Data(body)
        let reply: [UInt8]
        if var queued = responses[key], !queued.isEmpty {
            reply = queued.removeFirst()
            responses[key] = queued
        } else {
            reply = [0xFB]
        }
        return Data([0xFE, 0xFE, 0xE0, address] + reply + [0xFD])
    }
    func waitForPausedRead() async -> Bool {
        // Sleeps rather than yields, with a wide window: dozens of yield-spinning
        // waits in parallel starved CI's small runner past 2 s (2026-12-10).
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < deadline {
            if paused != nil { return true }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return false
    }
    func resumeRead() {
        paused?.resume()
        paused = nil
    }
}
