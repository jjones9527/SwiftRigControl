import Foundation
import Testing
@testable import RigControl

/// Bench checks for the pre-v1.5.0 review C1 and I1 fixes (project review
/// 2026-12-08, T7): an unkey must reach the radio from a cancelled task, and
/// must not wait behind queued CAT polls. The mock versions are in
/// `UnkeyPriorityTests`; these repeat them on a real radio, so the bench check
/// is one command. They key the transmitter: each asks for the same dummy-load
/// confirmation as the suites' PTT tests and unkeys before returning.
enum UnkeyHardwareChecks {

    /// Keys at low power on 14.200 MHz USB after the operator confirms.
    private static func keyAtLowPower(_ rig: RigController, radioName: String) async throws -> Bool {
        guard HardwareTestHelpers.confirmPTTTest(radioName: radioName) else {
            print("   Skipped by user")
            return false
        }
        try await rig.setPower(10)
        try await rig.setFrequency(14_200_000, vfo: .a)
        try await rig.setMode(.usb, vfo: .a)
        try await Task.sleep(for: .seconds(2))
        print("   🔴 PTT ON")
        try await rig.setPTT(true)
        #expect(try await rig.isPTTEnabled(), "PTT should be ON")
        return true
    }

    /// Reads PTT until it reports off, for up to `limit`.
    private static func waitForUnkeyed(_ rig: RigController, limit: Duration = .seconds(2)) async throws -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + limit
        while clock.now < deadline {
            if try await !rig.isPTTEnabled() { return true }
            try await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    /// C1: `setPTT(false)` called from a task that is already cancelled
    /// still unkeys the radio.
    static func unkeyFromACancelledTask(_ rig: RigController, radioName: String) async throws {
        print("\n📡 Test: unkey from a cancelled task")
        guard try await keyAtLowPower(rig, radioName: radioName) else { return }
        try await Task.sleep(for: .milliseconds(300))

        let result = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await Result<Void, any Error>(awaiting: { try await rig.setPTT(false) })
        }.value
        let unkeyed = try await waitForUnkeyed(rig)
        if !unkeyed { try? await rig.setPTT(false) }    // never leave it keyed
        #expect(throws: Never.self) { try result.get() }
        #expect(unkeyed, "The radio must report PTT off after an unkey from a cancelled task")
        print(unkeyed ? "   ✓ Unkeyed\n" : "   ✗ Still keyed; unkeyed again\n")
    }

    /// I1: an unkey issued behind a queue of frequency reads goes ahead of
    /// them; it waits only for the read already on the wire.
    static func unkeyBehindQueuedPolls(_ rig: RigController, radioName: String, polls: Int = 20) async throws {
        print("\n📡 Test: unkey behind \(polls) queued polls")
        guard try await keyAtLowPower(rig, radioName: radioName) else { return }

        let reads = (0..<polls).map { _ in Task { try? await rig.frequency(vfo: .a, cached: false) } }
        try await Task.sleep(for: .milliseconds(20))
        let clock = ContinuousClock()
        let start = clock.now
        let unkey = await Result<Void, any Error>(awaiting: { try await rig.setPTT(false) })
        let elapsed = clock.now - start
        let unkeyed = try await waitForUnkeyed(rig)
        if !unkeyed { try? await rig.setPTT(false) }
        for read in reads { _ = await read.value }

        print("   Unkey took \(elapsed) with \(polls) reads queued")
        #expect(throws: Never.self) { try unkey.get() }
        #expect(unkeyed, "The radio must report PTT off")
        // One read in flight plus the unkey's own exchange; the queue of
        // `polls` reads would take several seconds if the unkey waited.
        #expect(elapsed < .seconds(1.5), "The unkey waited behind the queued reads (\(elapsed))")
    }
}

private extension Result where Failure == any Error {
    init(awaiting body: () async throws -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}
