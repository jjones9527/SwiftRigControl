import Foundation
import Testing
@testable import RigControl

/// `RigController.startSpectrumScope()`: `27 10` / `27 11` as Hamlib's
/// `RIG_FUNC_SCOPE` / `RIG_FUNC_SPECTRUM` send them (`rigs/icom/icom.c:7415-7427`,
/// Hamlib `ba5c3640c`), and `27 00` sweeps read between and during
/// commands. Mock-tested only.
@Suite struct IcomSpectrumScopeStreamTests {

    /// Collects sweeps from a stream.
    actor SweepLog {
        private(set) var sweeps: [ScopeFrame] = []
        private(set) var ended = false
        func add(_ sweep: ScopeFrame) { sweeps.append(sweep) }
        func end() { ended = true }
    }

    private func connect(_ radio: RadioDefinition, bus: CIVBusRadio) async throws -> RigController {
        let rig = try RigController(radio: radio, transport: bus)
        try await rig.connect()
        return rig
    }

    private func collect(_ stream: AsyncStream<ScopeFrame>) -> (SweepLog, Task<Void, Never>) {
        let log = SweepLog()
        let task = Task {
            for await sweep in stream { await log.add(sweep) }
            await log.end()
        }
        return (log, task)
    }

    /// `FE FE E0 <radio> 27 00 <body> FD` for each USB division.
    private func usbFrames(_ bus: CIVBusRadio, scope: UInt8 = 0, points: [UInt8]) -> [[UInt8]] {
        IcomSpectrumScopeAssemblerTests.usbSweep(
            scope: scope, header: IcomSpectrumScopeAssemblerTests.scrollFHeader, points: points
        ).map { bus.reply([0x27, 0x00] + $0) }
    }

    private static let points = IcomSpectrumScopeAssemblerTests.ramp(475, max: 160)

    private func command(_ bus: CIVBusRadio, _ body: [UInt8]) -> [UInt8] {
        [0xFE, 0xFE, bus.address, 0xE0] + body + [0xFD]
    }

    @Test func ic9700SwitchesScopeAndOutputOnAndStreamsIdleSweeps() async throws {
        let bus = CIVBusRadio()
        let rig = try await connect(.Icom.ic9700(), bus: bus)
        let before = await bus.writes.count

        let (log, task) = collect(try await rig.startSpectrumScope())
        defer { task.cancel() }
        #expect(Array(await bus.writes.dropFirst(before)) == [
            command(bus, [0x27, 0x10, 0x01]), command(bus, [0x27, 0x11, 0x01]),
        ])
        #expect(await rig.isStreamingSpectrumScope)

        for frame in usbFrames(bus, points: Self.points) + usbFrames(bus, scope: 1, points: Self.points) {
            await bus.push(frame)
        }
        #expect(await pollUntil { await log.sweeps.count == 2 })
        #expect(await log.sweeps.map(\.receiver) == [.main, .sub])
        #expect(await log.sweeps.first?.amplitudes == Self.points)
        #expect(await log.sweeps.first?.lowEdgeHz == -10_000)
        await rig.disconnect()
    }

    /// Hamlib declares no `RIG_FUNC_SCOPE` for the IC-7610 (`ic7610.c:41`):
    /// only data output is switched.
    @Test func ic7610OnlySwitchesDataOutput() async throws {
        let bus = CIVBusRadio(address: 0x98)
        let rig = try await connect(.Icom.ic7610(), bus: bus)
        let before = await bus.writes.count
        _ = try await rig.startSpectrumScope()
        #expect(Array(await bus.writes.dropFirst(before)) == [command(bus, [0x27, 0x11, 0x01])])
        await rig.disconnect()
    }

    /// With output on, a sweep's 11 frames can arrive before a reply; the
    /// command still gets its reply and the sweep is kept.
    @Test func sweepInterleavedWithACommandReply() async throws {
        let bus = CIVBusRadio()
        let frames = usbFrames(bus, points: Self.points)
        let rig = try await connect(.Icom.ic9700(), bus: bus)
        let (log, task) = collect(try await rig.startSpectrumScope())
        defer { task.cancel() }
        await bus.setResponder { body in
            guard body == [0x1C, 0x00] else { return [[0xFB]] }
            return []   // answered below, after the sweep
        }
        await bus.setEchoes(true)
        await rig.stopUnsolicitedUpdates()   // no effect: the scope keeps its reader

        let reply = bus.reply([0x1C, 0x00, 0x01])
        let read = Task { try await rig.isPTTEnabled() }
        #expect(await pollUntil { await bus.writes.last == self.command(bus, [0x1C, 0x00]) })
        for frame in frames { await bus.push(frame) }
        await bus.push(reply)

        #expect(try await read.value)
        #expect(await pollUntil { await log.sweeps.count == 1 })
        #expect(await log.sweeps.first?.amplitudes == Self.points)
        await rig.disconnect()
    }

    @Test func stopTurnsOutputOffAndEndsTheStream() async throws {
        let bus = CIVBusRadio()
        let rig = try await connect(.Icom.ic9700(), bus: bus)
        let (log, task) = collect(try await rig.startSpectrumScope())
        defer { task.cancel() }

        try await rig.stopSpectrumScope()
        #expect(await bus.writes.last == command(bus, [0x27, 0x11, 0x00]))
        #expect(await pollUntil { await log.ended })
        #expect(await !rig.isStreamingSpectrumScope)
        let icom = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        #expect(await icom.asyncReception.task == nil)
        await rig.disconnect()
    }

    @Test func disconnectTurnsOutputOffAndEndsTheStream() async throws {
        let bus = CIVBusRadio()
        let rig = try await connect(.Icom.ic9700(), bus: bus)
        let (log, task) = collect(try await rig.startSpectrumScope())
        defer { task.cancel() }

        await rig.disconnect()
        #expect(await bus.writes.last == command(bus, [0x27, 0x11, 0x00]))
        #expect(await pollUntil { await log.ended })
    }

    /// Cancelling the reading task turns output off.
    @Test func droppingTheStreamTurnsOutputOff() async throws {
        let bus = CIVBusRadio()
        let rig = try await connect(.Icom.ic9700(), bus: bus)
        let (_, task) = collect(try await rig.startSpectrumScope())
        task.cancel()
        #expect(await pollUntil { await bus.writes.last == self.command(bus, [0x27, 0x11, 0x00]) })
        #expect(await pollUntil { await !rig.isStreamingSpectrumScope })
        await rig.disconnect()
    }

    /// The scope keeps running when unsolicited updates stop, and the
    /// reader keeps running for updates when the scope stops.
    @Test func scopeAndUpdatesShareOneReader() async throws {
        let bus = CIVBusRadio()
        let rig = try await connect(.Icom.ic9700(), bus: bus)
        let icom = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        try await rig.startUnsolicitedUpdates()
        let reader = await icom.asyncReception.generation
        _ = try await rig.startSpectrumScope()
        #expect(await icom.asyncReception.generation == reader)
        try await rig.stopSpectrumScope()
        #expect(await rig.isListeningForUnsolicitedUpdates)
        #expect(await icom.asyncReception.task != nil)
        await rig.disconnect()
    }

    @Test func rejectedCommandEndsTheStream() async throws {
        let bus = CIVBusRadio()
        await bus.setResponder { _ in [[0xFA]] }
        let rig = try await connect(.Icom.ic9700(), bus: bus)
        await #expect(throws: RigError.self) { _ = try await rig.startSpectrumScope() }
        #expect(await !rig.isStreamingSpectrumScope)
        await rig.disconnect()
    }

    /// The IC-705 has Hamlib scope caps (`ic705.c:188-195`, `RIG_FUNC_SCOPE`
    /// at 42). Its pre-command flush is off while the stream runs, so
    /// sweeps queued ahead of a reply are kept.
    @Test func ic705StreamsSweepsWithoutFlushing() async throws {
        let bus = CIVBusRadio(address: 0xA4, echoes: true)
        await bus.setResponder { body in
            body == [0x1C, 0x00] ? [[0x1C, 0x00, 0x00]] : [[0xFB]]
        }
        let rig = try await connect(.Icom.ic705(), bus: bus)
        let before = await bus.writes.count

        let (log, task) = collect(try await rig.startSpectrumScope())
        defer { task.cancel() }
        #expect(Array(await bus.writes.dropFirst(before)) == [
            command(bus, [0x27, 0x10, 0x01]), command(bus, [0x27, 0x11, 0x01]),
        ])
        let flushes = await bus.flushes
        for frame in usbFrames(bus, points: Self.points) { await bus.push(frame) }
        #expect(try await rig.isPTTEnabled() == false)
        #expect(await pollUntil { await log.sweeps.count == 1 })
        #expect(await log.sweeps.first?.amplitudes == Self.points)
        #expect(await bus.flushes == flushes)
        await rig.disconnect()
    }

    @Test(arguments: [RadioDefinition.Icom.ic7600(), RadioDefinition.Icom.ic7100()])
    func radiosWithoutUsableScopeDataRefuse(radio: RadioDefinition) async throws {
        let bus = CIVBusRadio(address: radio.civAddress ?? 0x7A)
        let rig = try await connect(radio, bus: bus)
        let before = await bus.writes.count
        do {
            _ = try await rig.startSpectrumScope()
            Issue.record("expected unsupportedOperation")
        } catch RigError.unsupportedOperation {
        }
        #expect(await bus.writes.count == before)
        await rig.disconnect()
    }

    @Test func nonIcomAndDisconnectedRefuse() async throws {
        let dummy = try RigController(radio: .dummy(), connection: .mock)
        try await dummy.connect()
        do {
            _ = try await dummy.startSpectrumScope()
            Issue.record("expected unsupportedOperation")
        } catch RigError.unsupportedOperation {
        }
        await dummy.disconnect()

        let rig = try RigController(radio: .Icom.ic9700(), transport: CIVBusRadio())
        await #expect(throws: RigError.notConnected) { _ = try await rig.startSpectrumScope() }
    }
}
