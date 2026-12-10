import Foundation
import Testing
@testable import RigControl

/// Bench check for CAT interleaving: frequency changes while a status poll
/// runs concurrently, the way MacWinlink's gateway browser tunes while its
/// `RadioControlService` polls frequency, mode and PTT every 2 s.
///
/// Through v1.4.1 the two could interleave on the wire and read each other's
/// replies; about one tune in four failed on an IC-7600 with "Radio rejected
/// VFO selection" or an invalid response (MacWinlink diagnosis 2026-12-10).
/// v1.5.0 serializes each operation with `CATTransactionGate` and skips stray
/// replies (`frame.c:438-454`). The mock version is
/// `IcomTransactionTests.frequencyWriteKeepsReceiverSelectionUntilAcknowledged`;
/// this repeats it on a real radio. Sequential checks such as
/// `rapidFrequencyChanges` cannot catch the failure.
///
/// Receive only: it never keys the transmitter.
enum TuneUnderPollHardwareChecks {

    /// Tunes `tunes` times while a poller reads frequency, mode and PTT back
    /// to back with `pollGap` between rounds. Each tune is read back. Expects
    /// no tune error, no readback mismatch and no poll error.
    static func tuneWhilePolling(
        _ rig: RigController,
        tunes: Int = 60,
        pollGap: Duration = .milliseconds(20),
        baseFrequency: UInt64 = 14_070_000
    ) async throws {
        print("\n📡 Test: \(tunes) frequency changes under a concurrent status poll")
        try await rig.setMode(.usb, vfo: .a)

        // Stopped with a flag, not `cancel()`, so this check measures only
        // interleaving; cancellation has its own check
        // (`CancelledCommandHardwareChecks`).
        let stop = StopFlag()
        let poller = Task { () -> (rounds: Int, errors: [String]) in
            var rounds = 0
            var errors: [String] = []
            while await !stop.isSet {
                do {
                    _ = try await rig.frequency(vfo: .a, cached: false)
                    _ = try await rig.mode(vfo: .a, cached: false)
                    _ = try await rig.isPTTEnabled()
                    rounds += 1
                } catch {
                    errors.append("\(error)")
                }
                try? await Task.sleep(for: pollGap)
            }
            return (rounds, errors)
        }

        var tuneErrors: [String] = []
        var mismatches: [String] = []
        let clock = ContinuousClock()
        let start = clock.now
        for i in 0..<tunes {
            // Alternate between two halves of a 40 kHz window so every tune
            // is a real change, as a gateway click is.
            let hz = baseFrequency + UInt64((i % 2) * 20_000 + (i / 2) % 20 * 1_000)
            do {
                try await rig.setFrequency(hz, vfo: .a)
                let readBack = try await rig.frequency(vfo: .a, cached: false)
                if readBack != hz {
                    mismatches.append("tune \(i + 1): set \(hz), read \(readBack)")
                }
            } catch {
                tuneErrors.append("tune \(i + 1) (\(hz) Hz): \(error)")
            }
            if (i + 1) % 10 == 0 { print("   Progress: \(i + 1)/\(tunes)") }
        }
        let elapsed = clock.now - start

        await stop.set()
        let poll = await poller.value

        print("   \(tunes) tunes in \(elapsed); \(poll.rounds) poll rounds ran alongside")
        for line in tuneErrors + mismatches + poll.errors { print("   ✗ \(line)") }
        #expect(poll.rounds > 0, "The poller never completed a round, so nothing overlapped")
        #expect(tuneErrors.isEmpty, "\(tuneErrors.count) of \(tunes) tunes failed")
        #expect(mismatches.isEmpty, "\(mismatches.count) tunes read back the wrong frequency")
        #expect(poll.errors.isEmpty, "\(poll.errors.count) poll rounds failed")
        if tuneErrors.isEmpty, mismatches.isEmpty, poll.errors.isEmpty {
            print("   ✓ No failures\n")
        }
    }
}

private actor StopFlag {
    private(set) var isSet = false
    func set() { isSet = true }
}
