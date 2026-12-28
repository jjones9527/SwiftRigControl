import Foundation
@testable import RigControl

/// Records a controller's `events` from the moment its subscriber is
/// registered.
///
/// `RigController.events` registers its subscriber from a task the stream
/// starts, so a test that acts after a fixed pause can act before the
/// subscriber is in place on a loaded runner, and the event is lost.
/// Registration sends the connection-state replay, so ``start(_:)``
/// returns once that has arrived. Tests then wait for the event they need
/// with `pollUntil`, not for a fixed time.
actor RigEventLog {
    private(set) var events: [RigStateEvent] = []
    private var task: Task<Void, Never>?

    /// Subscribes to `rig.events` and returns once the subscriber is
    /// registered (or after 10 s, when the test's own waits then fail).
    static func start(_ rig: RigController) async -> RigEventLog {
        let log = RigEventLog()
        await log.attach(rig)
        _ = await pollUntil { await !log.events.isEmpty }
        return log
    }

    private func attach(_ rig: RigController) {
        let stream = rig.events
        task = Task { [weak self] in
            for await event in stream { await self?.add(event) }
        }
    }

    private func add(_ event: RigStateEvent) { events.append(event) }

    /// Ends the subscription.
    func stop() {
        task?.cancel()
        task = nil
    }

    /// Frequency events, in order, after the replay.
    var frequencies: [(vfo: VFO, hz: UInt64)] {
        events.compactMap { event in
            if case .frequencyChanged(let vfo, let hz) = event { return (vfo, hz) }
            return nil
        }
    }
}
