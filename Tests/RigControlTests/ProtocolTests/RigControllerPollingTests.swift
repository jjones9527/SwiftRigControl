import Foundation
import Testing
@testable import RigControl

/// Tests for the Phase 2.2 polled state broadcaster.
///
/// These tests use fast polling intervals (50–200 ms) and generous
/// collection windows (1 s) so they don't flake under CI noise. The
/// dummy radio's `simulateSignalStrength(raw:)` test helper lets us
/// drive observed S-meter changes deterministically.
@Suite struct RigControllerPollingTests {

    /// Standard test radio: dummy, no frequency restrictions.
    private func makeRig() async throws -> RigController {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        return rig
    }

    /// Collect up to `expectedCount` events from `rig.events` within
    /// `maxWait` seconds. Returns whatever arrived.
    private func collectEvents(
        from rig: RigController,
        expectedCount: Int,
        maxWait: TimeInterval = 1.0
    ) async -> [RigStateEvent] {
        let stream = rig.events
        let collector = Task<[RigStateEvent], Never> {
            var collected: [RigStateEvent] = []
            for await event in stream {
                collected.append(event)
                if collected.count >= expectedCount { break }
            }
            return collected
        }
        let timeout = Task {
            try await Task.sleep(nanoseconds: UInt64(maxWait * 1_000_000_000))
            collector.cancel()
        }
        defer { timeout.cancel() }
        return await collector.value
    }

    // MARK: - Lifecycle

    @Test func isPollingFlag() async throws {
        let rig = try await makeRig()
        #expect(await rig.isPolling == false)

        await rig.startPolling()
        #expect(await rig.isPolling == true)

        await rig.stopPolling()
        #expect(await rig.isPolling == false)
    }

    @Test func disabledConfigurationStartsNothing() async throws {
        let rig = try await makeRig()
        await rig.startPolling(.disabled)
        #expect(await rig.isPolling == false)
    }

    @Test func disconnectStopsPolling() async throws {
        let rig = try await makeRig()
        await rig.startPolling()
        #expect(await rig.isPolling == true)

        await rig.disconnect()
        #expect(await rig.isPolling == false)
    }

    @Test func startPollingTwiceReplacesPreviousBatch() async throws {
        let rig = try await makeRig()

        await rig.startPolling(.init(signalStrength: 0.1, frequency: nil, mode: nil, ptt: nil))
        #expect(await rig.isPolling == true)

        // Restart with a different field — previous batch must be
        // replaced (not added to).
        await rig.startPolling(.init(signalStrength: nil, frequency: 0.1, mode: nil, ptt: nil))
        #expect(await rig.isPolling == true)

        await rig.stopPolling()
    }

    // MARK: - Emission

    @Test func signalStrengthEmitsEveryPoll() async throws {
        let rig = try await makeRig()
        // Fast poll, signal-strength only.
        await rig.startPolling(.init(
            signalStrength: 0.05,  // 50 ms → ~20 samples per second
            frequency: nil,
            mode: nil,
            ptt: nil
        ))

        // With 50 ms cadence six events (the connection-state replay and
        // five samples) take about 250 ms. Collection stops at six, so the
        // 10 s ceiling costs nothing here; 0.5 s was too short for a loaded
        // CI runner.
        let events = await collectEvents(from: rig, expectedCount: 6, maxWait: 10)

        let signalEvents = events.filter {
            if case .signalStrengthChanged = $0 { return true }
            return false
        }
        // Lower-bound the count generously — we want to know polling
        // is happening, not nail an exact rate.
        #expect(signalEvents.count >= 2, "expected at least 2 signal-strength events, got \(signalEvents.count)")

        await rig.stopPolling()
    }

    /// Records every event from `rig.events` once its subscription is
    /// registered (the connection-state replay has arrived).
    private actor EventLog {
        private(set) var events: [RigStateEvent] = []
        func add(_ event: RigStateEvent) { events.append(event) }

        static func subscribe(_ rig: RigController) async -> (EventLog, Task<Void, Never>) {
            let log = EventLog()
            let task = Task { for await event in rig.events { await log.add(event) } }
            _ = await pollUntil { await !log.events.isEmpty }
            return (log, task)
        }
    }

    private func frequencies(_ log: EventLog) async -> [UInt64] {
        await log.events.compactMap { event -> UInt64? in
            if case .frequencyChanged(_, let hz) = event { return hz }
            return nil
        }
    }

    private func pttStates(_ log: EventLog) async -> [Bool] {
        await log.events.compactMap { event -> Bool? in
            if case .pttChanged(let on) = event { return on }
            return nil
        }
    }

    /// Changes made behind the controller's back reach the stream through
    /// the poller. Each change waits for its event before the next is made:
    /// with fixed 100 ms gaps a poller starved on a loaded runner could miss
    /// the first value altogether.
    @Test func frequencyOnlyEmitsOnChange() async throws {
        let rig = try await makeRig()
        let proto = await rig.rawProtocol as! DummyCATProtocol
        let (log, task) = await EventLog.subscribe(rig)
        defer { task.cancel() }

        await rig.startPolling(.init(
            signalStrength: nil,
            frequency: 0.05,
            mode: nil,
            ptt: nil
        ))

        try await proto.setFrequency(7_074_000, vfo: .a)   // → change → emit
        #expect(await pollUntil { await self.frequencies(log).contains(7_074_000) })
        try await proto.setFrequency(14_074_000, vfo: .a)  // → change → emit
        #expect(await pollUntil { await self.frequencies(log).contains(14_074_000) })

        await rig.stopPolling()
    }

    /// PTT changed directly on the protocol (as front-panel mic PTT would,
    /// bypassing `RigController.setPTT`) is seen by the poller. Each change
    /// waits for its event, for the reason above.
    @Test func pttPolledChangesEmit() async throws {
        let rig = try await makeRig()
        let proto = await rig.rawProtocol as! DummyCATProtocol
        let (log, task) = await EventLog.subscribe(rig)
        defer { task.cancel() }

        await rig.startPolling(.init(
            signalStrength: nil,
            frequency: nil,
            mode: nil,
            ptt: 0.05
        ))

        try await proto.setPTT(true)
        #expect(await pollUntil { await self.pttStates(log).contains(true) })
        try await proto.setPTT(false)
        #expect(await pollUntil { await self.pttStates(log).last == false })

        await rig.stopPolling()
    }

    // MARK: - Configuration shapes

    @Test func uniformConfigurationSetsAllFields() {
        let config = RigController.PollingConfiguration.uniform(every: 0.5)
        #expect(config.signalStrength == 0.5)
        #expect(config.frequency == 0.5)
        #expect(config.mode == 0.5)
        #expect(config.ptt == 0.5)
    }

    @Test func disabledConfigurationHasNoIntervals() {
        let config = RigController.PollingConfiguration.disabled
        #expect(config.signalStrength == nil)
        #expect(config.frequency == nil)
        #expect(config.mode == nil)
        #expect(config.ptt == nil)
    }

    @Test func defaultsAreSensible() {
        let config = RigController.PollingConfiguration()
        // The defaults are tunable, but they must at least be
        // positive — guards against accidentally setting one to 0.
        #expect((config.signalStrength ?? 0) > 0)
        #expect((config.frequency ?? 0) > 0)
        #expect((config.mode ?? 0) > 0)
        #expect((config.ptt ?? 0) > 0)
    }
}
