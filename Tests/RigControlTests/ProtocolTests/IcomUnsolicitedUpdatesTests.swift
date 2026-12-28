import Foundation
import Testing
@testable import RigControl

/// `RigController.startUnsolicitedUpdates()`: the idle reader that decodes
/// CI-V transceive frames between commands (Hamlib's `async` option,
/// `src/rig.c:9690-9785` at `ba5c3640c`). Mock-tested only.
@Suite struct IcomUnsolicitedUpdatesTests {

    /// Collects controller events.
    actor EventLog {
        private(set) var events: [RigStateEvent] = []
        func add(_ event: RigStateEvent) { events.append(event) }
        func contains(_ event: RigStateEvent) -> Bool { events.contains(event) }
    }

    private static let bcd14074: [UInt8] = [0x00, 0x40, 0x07, 0x14, 0x00]

    private func connect(
        _ radio: RadioDefinition = .Icom.ic9700(), bus: CIVBusRadio
    ) async throws -> (RigController, IcomCIVProtocol) {
        let rig = try RigController(radio: radio, transport: bus)
        try await rig.connect()
        let icom = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        return (rig, icom)
    }

    /// Subscribes and waits until the subscription is live (the controller
    /// replays the connection state to a new subscriber).
    private func subscribe(_ rig: RigController) async -> (EventLog, Task<Void, Never>) {
        let log = EventLog()
        let task = Task { for await event in rig.events { await log.add(event) } }
        _ = await pollUntil { await log.contains(.connectionStateChanged(.connected)) }
        return (log, task)
    }

    @Test func idleFrequencyBroadcastIsPublished() async throws {
        let bus = CIVBusRadio()
        let (rig, _) = try await connect(bus: bus)
        let (log, task) = await subscribe(rig)
        defer { task.cancel() }

        try await rig.startUnsolicitedUpdates()
        #expect(await rig.isListeningForUnsolicitedUpdates)
        await bus.push(bus.broadcast([0x00] + Self.bcd14074))

        #expect(await pollUntil { await log.contains(.frequencyChanged(vfo: .a, hz: 14_074_000)) })
        await rig.disconnect()
    }

    @Test func idleModeBroadcastIsPublished() async throws {
        let bus = CIVBusRadio()
        let (rig, _) = try await connect(bus: bus)
        let (log, task) = await subscribe(rig)
        defer { task.cancel() }

        try await rig.startUnsolicitedUpdates()
        await bus.push(bus.broadcast([0x01, 0x01, 0x01]))   // USB, FIL1

        #expect(await pollUntil { await log.contains(.modeChanged(vfo: .a, mode: .usb)) })
        await rig.disconnect()
    }

    /// Without the listener, nothing reads the port between commands.
    @Test func withoutListeningNothingIsRead() async throws {
        let bus = CIVBusRadio()
        let (rig, _) = try await connect(bus: bus)
        await bus.push(bus.broadcast([0x00] + Self.bcd14074))
        try await Task.sleep(for: .milliseconds(100))
        #expect(await !bus.pending.isEmpty)
        #expect(await !rig.isListeningForUnsolicitedUpdates)
        await rig.disconnect()
    }

    /// The reader takes the gate only when it is free: it never reads, or
    /// queues, while a command holds it.
    @Test func idleReadNeverQueuesBehindACommand() async throws {
        let bus = CIVBusRadio()
        let (rig, icom) = try await connect(bus: bus)
        let gate = await icom.transactionGate
        await gate.acquire()
        let before = await bus.readCalls
        #expect(await icom.idleRead() == .busy)
        #expect(await bus.readCalls == before)
        #expect(await gate.waitingCount == 0)
        await gate.release()
        await rig.disconnect()
    }

    /// A command (or an unkey) that arrives while the reader is in a read
    /// waits for that read only: the gate passes straight to it. With a 5 s
    /// slice that is about 5 s, and waiting for a second read would take
    /// 10 s; the 7.5 s bound sits midway, leaving a loaded runner 2.5 s
    /// (a 2 s slice against 3.5 s left 1.5 s).
    @Test(arguments: [false, true])
    func commandWaitsAtMostOneSlice(unkey: Bool) async throws {
        let bus = CIVBusRadio()
        await bus.setResponder { body in
            body == [0x1C, 0x00] ? [[0x1C, 0x00, 0x00]] : [[0xFB]]
        }
        let (rig, icom) = try await connect(bus: bus)
        await icom.setIdleReadSlice(.seconds(5))
        let reads = await bus.readCalls
        try await rig.startUnsolicitedUpdates()
        #expect(await pollUntil { await bus.readCalls > reads })   // the reader is in its read

        let clock = ContinuousClock()
        let start = clock.now
        if unkey {
            try await rig.setPTT(false)
        } else {
            #expect(try await rig.isPTTEnabled() == false)
        }
        #expect(clock.now - start < .milliseconds(7500))
        await rig.disconnect()
    }

    /// An unkey cancels the reader's read instead of waiting for the rest of
    /// it: with a 10 s slice it is through well inside half of one (the
    /// earlier 2 s slice against a 1 s bound left a loaded runner little).
    @Test func unkeyPreemptsTheIdleRead() async throws {
        let bus = CIVBusRadio()
        let (rig, icom) = try await connect(bus: bus)
        await icom.setIdleReadSlice(.seconds(10))
        let reads = await bus.readCalls
        try await rig.startUnsolicitedUpdates()
        #expect(await pollUntil { await bus.readCalls > reads })   // the reader is in its read
        try await Task.sleep(for: .milliseconds(50))

        let clock = ContinuousClock()
        let start = clock.now
        try await rig.setPTT(false)
        #expect(clock.now - start < .seconds(5))
        #expect(await rig.isListeningForUnsolicitedUpdates)
        await rig.disconnect()
    }

    /// The gate runs the holder's handler when an unkey queues, or at once if
    /// one already waits; a plain command does not run it.
    @Test func gateTellsTheHolderAboutAQueuedUnkey() async throws {
        let gate = CATTransactionGate()
        let fired = FiredFlag()
        #expect(await gate.tryAcquire())
        await gate.onUnkeyQueued { Task { await fired.set() } }

        let command = Task { await gate.acquire(); await gate.release() }
        while await gate.waitingCount < 1 { await Task.yield() }
        try await Task.sleep(for: .milliseconds(20))
        #expect(await !fired.value)

        let unkey = Task {
            await CATTransactionGate.$unkeying.withValue(true) { await gate.acquire() }
            await gate.release()
        }
        #expect(await pollUntil { await fired.value })
        await gate.release()
        await unkey.value
        await command.value

        // Registered after the unkey queued: runs at once.
        #expect(await gate.tryAcquire())
        let late = FiredFlag()
        let second = Task {
            await CATTransactionGate.$unkeying.withValue(true) { await gate.acquire() }
            await gate.release()
        }
        while await !gate.unkeyWaiting { await Task.yield() }
        await gate.onUnkeyQueued { Task { await late.set() } }
        #expect(await pollUntil { await late.value })
        await gate.release()
        await second.value
    }

    actor FiredFlag {
        private(set) var value = false
        func set() { value = true }
    }

    /// A broadcast that arrives just before a command's reply is published
    /// and does not displace the reply.
    @Test func commandWhileListeningGetsItsReply() async throws {
        let bus = CIVBusRadio()
        let frequency = bus.broadcast([0x00] + Self.bcd14074)
        await bus.setResponder { body in
            body == [0x1C, 0x00] ? [[0x1C, 0x00, 0x01]] : [[0xFB]]
        }
        let (rig, _) = try await connect(bus: bus)
        let (log, task) = await subscribe(rig)
        defer { task.cancel() }
        try await rig.startUnsolicitedUpdates()

        for _ in 0..<5 {
            await bus.push(frequency)
            #expect(try await rig.isPTTEnabled())
        }
        #expect(await pollUntil { await log.contains(.frequencyChanged(vfo: .a, hz: 14_074_000)) })
        #expect(await bus.pending.isEmpty)
        await rig.disconnect()
    }

    /// A frame split across the reader's reads is reassembled, by the next
    /// read or by the next command's receive.
    @Test func frameSplitAcrossReadsIsKept() async throws {
        let bus = CIVBusRadio()
        await bus.setResponder { body in
            body == [0x1C, 0x00] ? [[0x1C, 0x00, 0x01]] : [[0xFB]]
        }
        let (rig, icom) = try await connect(bus: bus)
        let (log, task) = await subscribe(rig)
        defer { task.cancel() }
        try await rig.startUnsolicitedUpdates()

        // The reader finishes the frame.
        let first = bus.broadcast([0x00] + Self.bcd14074)
        await bus.push(Array(first.prefix(6)))
        #expect(await pollUntil { await bus.pending.isEmpty })
        await bus.push(Array(first.dropFirst(6)))
        #expect(await pollUntil { await log.contains(.frequencyChanged(vfo: .a, hz: 14_074_000)) })

        // The next command finishes it.
        let second = bus.broadcast([0x00, 0x00, 0x00, 0x50, 0x45, 0x01])   // 145.5 MHz
        await bus.push(Array(second.prefix(7)))
        // Wait for the carry, not for the bus to empty: the reader takes the
        // bytes off the bus before it resumes on the actor to append them, and
        // a loaded CI runner checked the carry in between.
        #expect(await pollUntil { await icom.asyncReception.carry == Array(second.prefix(7)) })
        await rig.stopUnsolicitedUpdates()
        #expect(await pollUntil { await icom.asyncReception.task == nil })
        #expect(await icom.asyncReception.carry == Array(second.prefix(7)))
        await bus.push(Array(second.dropFirst(7)))
        #expect(try await rig.isPTTEnabled())
        #expect(await pollUntil { await log.contains(.frequencyChanged(vfo: .a, hz: 145_500_000)) })
        await rig.disconnect()
    }

    /// Idle reads see no echo, so they leave the learned echo state alone.
    @Test(arguments: [false, true])
    func idleReadingLeavesEchoLearningAlone(echoes: Bool) async throws {
        let bus = CIVBusRadio(echoes: false)
        let (rig, icom) = try await connect(bus: bus)
        let (log, task) = await subscribe(rig)
        defer { task.cancel() }
        await bus.setEchoes(echoes)
        let learned = await icom.linkEchoes

        try await rig.startUnsolicitedUpdates()
        await bus.push(bus.broadcast([0x00] + Self.bcd14074))
        #expect(await pollUntil { await log.contains(.frequencyChanged(vfo: .a, hz: 14_074_000)) })
        #expect(await icom.linkEchoes == learned)

        try await rig.setPTT(false)
        #expect(await icom.linkEchoes == echoes)
        await bus.push(bus.broadcast([0x00, 0x00, 0x00, 0x50, 0x45, 0x01]))
        #expect(await pollUntil { await log.contains(.frequencyChanged(vfo: .a, hz: 145_500_000)) })
        #expect(await icom.linkEchoes == echoes)
        #expect(await bus.pending.isEmpty)
        await rig.disconnect()
    }

    @Test func disconnectStopsListening() async throws {
        let bus = CIVBusRadio()
        let (rig, icom) = try await connect(bus: bus)
        try await rig.startUnsolicitedUpdates()
        #expect(await pollUntil { await bus.readCalls > 0 })

        await rig.disconnect()
        #expect(await !rig.isListeningForUnsolicitedUpdates)
        #expect(await icom.asyncReception.task == nil)
        await #expect(throws: RigError.notConnected) { try await rig.startUnsolicitedUpdates() }
    }

    @Test func stopIsIdempotent() async throws {
        let bus = CIVBusRadio()
        let (rig, icom) = try await connect(bus: bus)
        await rig.stopUnsolicitedUpdates()
        try await rig.startUnsolicitedUpdates()
        try await rig.startUnsolicitedUpdates()
        await rig.stopUnsolicitedUpdates()
        await rig.stopUnsolicitedUpdates()
        #expect(await !rig.isListeningForUnsolicitedUpdates)
        #expect(await icom.asyncReception.task == nil)
        await rig.disconnect()
    }

    /// The IC-7100 and IC-705 flush the port before every command, except
    /// while the reader runs: the flush would throw the reports away (Hamlib's
    /// `rig_flush` is a no-op with `async` on, `src/misc.c:2494-2503`).
    @Test(arguments: [RadioDefinition.Icom.ic7100(), RadioDefinition.Icom.ic705()])
    func flushingModelsListenWithoutFlushing(radio: RadioDefinition) async throws {
        let bus = CIVBusRadio(address: radio.civAddress ?? 0x88, echoes: true)
        await bus.setResponder { body in
            body == [0x1C, 0x00] ? [[0x1C, 0x00, 0x00]] : [[0xFB]]
        }
        let (rig, icom) = try await connect(radio, bus: bus)
        let (log, task) = await subscribe(rig)
        defer { task.cancel() }

        // Not listening: every command flushes, as before.
        var flushes = await bus.flushes
        #expect(try await rig.isPTTEnabled() == false)
        #expect(await bus.flushes == flushes + 1)
        #expect(await icom.flushesBeforeEachCommand)

        try await rig.startUnsolicitedUpdates()
        #expect(await rig.isListeningForUnsolicitedUpdates)
        #expect(await !icom.flushesBeforeEachCommand)
        flushes = await bus.flushes
        // A report the radio sends just before a command reaches the events.
        await bus.push(bus.broadcast([0x00] + Self.bcd14074))
        #expect(try await rig.isPTTEnabled() == false)
        #expect(await bus.flushes == flushes)
        #expect(await pollUntil { await log.contains(.frequencyChanged(vfo: .a, hz: 14_074_000)) })

        // Stopping brings the flush back.
        await rig.stopUnsolicitedUpdates()
        flushes = await bus.flushes
        #expect(try await rig.isPTTEnabled() == false)
        #expect(await bus.flushes == flushes + 1)
        await rig.disconnect()
    }

    @Test func nonIcomRefuses() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        do {
            try await rig.startUnsolicitedUpdates()
            Issue.record("expected unsupportedOperation")
        } catch RigError.unsupportedOperation {
        }
        #expect(await !rig.isListeningForUnsolicitedUpdates)
        await rig.disconnect()
    }

    @Test func refusesBeforeConnect() async throws {
        let rig = try RigController(radio: .Icom.ic9700(), transport: CIVBusRadio())
        await #expect(throws: RigError.notConnected) { try await rig.startUnsolicitedUpdates() }
    }
}
