import Foundation
import Testing
@testable import RigControl

/// Bench check for a command cancelled while it waits for the radio's reply.
///
/// Until the fix, the cancelled command stopped reading and left its reply on
/// the port; the next one or two commands took it and threw `invalidResponse`
/// (IC-7600, 30 of 30 trials, 2026-12-10). MacWinlink's gateway browser
/// cancels a tune already under way when the operator clicks again. The mock
/// version is `TransactionCancellationTests`. Receive only.
enum CancelledCommandHardwareChecks {

    /// Cancels a frequency read, then a tune, after 1-15 ms, and checks the
    /// command after each. Tunes stay within 20 kHz above `home`.
    static func commandAfterACancelledCommand(
        _ rig: RigController, home: UInt64 = 14_074_000, trials: Int = 15
    ) async throws {
        print("\n📡 Test: the command after a cancelled command (\(trials) reads, \(trials) tunes)")
        try await rig.setFrequency(home, vfo: .a)
        var failures: [String] = []

        for i in 0..<trials {
            let delay = Duration.milliseconds(i % 15 + 1)
            let read = Task { try await rig.frequency(vfo: .a, cached: false) }
            try await Task.sleep(for: delay)
            read.cancel()
            _ = await read.result
            do {
                let hz = try await rig.frequency(vfo: .a, cached: false)
                if hz != home { failures.append("read \(i + 1) (cancel at \(delay)): read \(hz)") }
            } catch {
                failures.append("read \(i + 1) (cancel at \(delay)): \(error)")
            }
        }

        for i in 0..<trials {
            let delay = Duration.milliseconds(i % 15 + 1)
            let target: UInt64 = home + 6_000 + UInt64(i) * 1_000
            let tune = Task { try await rig.setFrequency(target, vfo: .a) }
            try await Task.sleep(for: delay)
            tune.cancel()
            _ = await tune.result
            do {
                try await rig.setFrequency(home, vfo: .a)
                let hz = try await rig.frequency(vfo: .a, cached: false)
                if hz != home { failures.append("tune \(i + 1) (cancel at \(delay)): read \(hz)") }
            } catch {
                failures.append("tune \(i + 1) (cancel at \(delay)): \(error)")
            }
        }

        for line in failures { print("   ✗ \(line)") }
        #expect(failures.isEmpty, "\(failures.count) of \(trials * 2) commands after a cancelled one failed")
        if failures.isEmpty { print("   ✓ No failures\n") }
    }
}
