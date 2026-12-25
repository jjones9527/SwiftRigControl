import Foundation
import RigControl
import ValidationHelpers

// listen [8.1 8.2 8.6 8.17], scope [8.4 8.5 8.6]

/// Polls frequency and PTT every 250 ms and counts errors by kind.
@MainActor
final class Poller {
    private(set) var polls = 0
    private(set) var errors: [String: Int] = [:]
    private var task: Task<Void, Never>?

    func start(_ rig: RigController) {
        task = Task { @MainActor in
            while !Task.isCancelled {
                for call in 0..<2 {
                    do {
                        if call == 0 { _ = try await rig.frequency(cached: false) } else { _ = try await rig.isPTTEnabled() }
                    } catch {
                        if Task.isCancelled { return }
                        self.errors[errorKind(error), default: 0] += 1
                        print("\(TracingTransport.timestamp()) RECORD poll error: \(error)")
                    }
                    self.polls += 1
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    func stop() async {
        task?.cancel()
        await task?.value
    }

    func report(to bench: Bench) {
        bench.record("\(polls) polls, errors \(errors.isEmpty ? "none" : errors.map { "\($0.key) \($0.value)" }.sorted().joined(separator: ", "))")
        let bad = (errors["invalidResponse"] ?? 0) + (errors["commandFailed"] ?? 0)
        bench.check(bad == 0, "no invalidResponse / commandFailed while polling")
    }
}

extension Bench {

    // MARK: - listen

    func listen() async throws {
        let seconds = Double(try options.int("--seconds", default: 30))
        let listening = !options.has("--no-listen")
        var priorTransceive: Bool?
        if options.has("--enable-transceive") {
            do {
                priorTransceive = try await rig.getFunction(.civTransceive)
                record("CI-V transceive was \(priorTransceive! ? "on" : "off")")
                try await rig.setFunction(.civTransceive, enabled: true)
                record("CI-V transceive set on")
            } catch {
                record("refused: civTransceive \(error)")
                priorTransceive = nil
            }
        }

        var started = false
        let tally = Tally()
        let events = Task { @MainActor [rig] in
            for await event in rig.events {
                let kind = String(String(describing: event).prefix { $0 != "(" })
                tally.counts[kind, default: 0] += 1
                self.record("event \(event)")
            }
        }
        if listening {
            do {
                try await rig.startUnsolicitedUpdates()
                started = true
                record("listening for \(Int(seconds)) s: turn the dial and change mode now")
            } catch where isUnsupported(error) {
                record("refused: \(error)")
            }
        } else {
            note("--no-listen: polling only, no wave-4 API started (8.17)")
        }
        let poller = Poller()
        if options.has("--poll") || !listening { poller.start(rig) }

        do { try await pause(seconds) } catch { note("interrupted early") }

        await poller.stop()
        if options.has("--poll") || !listening { poller.report(to: self) }
        if started { await rig.stopUnsolicitedUpdates() }
        events.cancel()
        let counts = tally.counts
        record("events by kind: \(counts.isEmpty ? "none" : counts.map { "\($0.key) \($0.value)" }.sorted().joined(separator: ", "))")
        if started {
            check((counts["frequencyChanged"] ?? 0) > 0, "frequencyChanged events arrived")
            if (counts["modeChanged"] ?? 0) == 0 { note("no modeChanged event (did you change mode?)") }
        }
        if let priorTransceive, !priorTransceive {
            do {
                try await rig.setFunction(.civTransceive, enabled: false)
                record("CI-V transceive restored off")
            } catch {
                fail("could not restore CI-V transceive off: \(error)")
            }
        }
    }

    // MARK: - scope

    func scope() async throws {
        let seconds = Double(try options.int("--seconds", default: 30))
        let expected = try options.int("--amplitudes", default: 475)
        let end = options.string("--end") ?? "stop"
        guard ["stop", "cancel", "disconnect"].contains(end) else { throw BenchError.usage("--end stop|cancel|disconnect") }

        let sweeps: AsyncStream<ScopeFrame>
        do {
            sweeps = try await rig.startSpectrumScope()
        } catch where isUnsupported(error) {
            record("refused: \(error)")
            return
        }
        record("scope streaming for \(Int(seconds)) s; show the Sub scope and change Center / Fixed / Scroll meanwhile")

        let stats = ScopeStats()
        let reader = Task { @MainActor in
            for await sweep in sweeps { stats.add(sweep, bench: self) }
            stats.finished = true
        }
        let poller = Poller()
        if options.has("--poll") { poller.start(rig) }
        let started = Date()
        var lastCount = 0
        do {
            for second in 1...max(1, Int(seconds)) {
                try await pause(1)
                record("t+\(second) s: \(stats.total - lastCount) sweeps/s (\(stats.mainCount) main, \(stats.subCount) sub so far)")
                lastCount = stats.total
            }
        } catch {
            note("interrupted early")
        }
        let elapsed = Date().timeIntervalSince(started)
        await poller.stop()
        if options.has("--poll") { poller.report(to: self) }

        let mark = await wire.writes.count
        switch end {
        case "stop":
            do { try await rig.stopSpectrumScope() } catch { fail("stopSpectrumScope: \(error)") }
            await waitForEnd(stats, reader)
        case "cancel":
            reader.cancel()
            try? await Task.sleep(for: .seconds(1))  // the library turns output off on cancellation
        default:
            await rig.disconnect()
            await waitForEnd(stats, reader)
        }
        let sentOff = await wire.wrote([0x27, 0x11, 0x00], since: mark)
        check(sentOff, "end by \(end) sent 27 11 00")

        record(String(format: "%d sweeps in %.1f s = %.2f sweeps/s (%d main, %d sub)",
                      stats.total, elapsed, Double(stats.total) / elapsed, stats.mainCount, stats.subCount))
        record("amplitudes per sweep: \(stats.amplitudeCounts.map { "\($0.key)×\($0.value)" }.sorted().joined(separator: ", "))")
        check(stats.total > 0, "sweeps arrived")
        check(stats.amplitudeCounts.keys.allSatisfy { $0 == expected }, "every sweep has \(expected) amplitudes")

        if end == "disconnect" {
            note("port-quiet check skipped: the transport is closed after disconnect")
        } else {
            try await checkQuiet()
        }
    }

    /// Waits up to 3 s for the sweep stream to finish, then stops reading.
    private func waitForEnd(_ stats: ScopeStats, _ reader: Task<Void, Never>) async {
        for _ in 0..<30 where !stats.finished { try? await Task.sleep(for: .milliseconds(100)) }
        if !stats.finished {
            fail("the sweep stream did not end within 3 s")
            reader.cancel()
        }
    }

    /// After the scope is off nothing is reading the port, so read it directly
    /// for 2 s and count what the radio still sends.
    private func checkQuiet() async throws {
        try? await Task.sleep(for: .milliseconds(500))
        try? await wire.flush()
        var bytes = 0
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            do {
                bytes += try await wire.read(timeout: max(0.05, deadline.timeIntervalSinceNow)).count
            } catch {
                break  // timeout: nothing more
            }
        }
        check(bytes == 0, "port quiet for 2 s after the stop (\(bytes) bytes received)")
    }
}

/// Counts and edges of the sweeps seen.
@MainActor
final class ScopeStats {
    private(set) var total = 0
    var finished = false
    private(set) var mainCount = 0
    private(set) var subCount = 0
    private(set) var amplitudeCounts: [Int: Int] = [:]
    private var lastShape: [String: String] = [:]

    func add(_ sweep: ScopeFrame, bench: Bench) {
        total += 1
        if sweep.receiver == .main { mainCount += 1 } else { subCount += 1 }
        amplitudeCounts[sweep.amplitudes.count, default: 0] += 1
        let shape = "mode \(sweep.mode), edges \(sweep.lowEdgeHz)...\(sweep.highEdgeHz) Hz, center \(sweep.centerHz), span \(sweep.spanHz), outOfRange \(sweep.isOutOfRange)"
        if lastShape["\(sweep.receiver)"] != shape {
            bench.record("sweep \(sweep.receiver): \(shape)")
            lastShape["\(sweep.receiver)"] = shape
        }
    }
}

/// Event counts by kind.
@MainActor
final class Tally {
    var counts: [String: Int] = [:]
}
