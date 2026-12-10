import Foundation
import Testing
@testable import RigControl

/// Bench check for the memory-channel API (`setMemoryChannel`,
/// `getMemoryChannel`, `clearMemoryChannel`), first run on hardware on
/// 2026-12-10. The rigctld `H`/`h` path cannot stand in for it on the Icom
/// bench radios: their Hamlib memory rows declare no fields (ic7100.c:290,
/// ic7600.c:249, ic9700.c:285, 8e7062d), so the bridge refuses `H` rather
/// than write zeros to every setting as Hamlib would.
///
/// It writes the channel, so the operator chooses an empty one; channel 99
/// exists on the IC-7100, IC-7600 and IC-9700. The channel is cleared
/// afterwards whether or not the read-back matched.
enum MemoryHardwareChecks {

    /// The scratch channel, overridable with `MEMORY_TEST_CHANNEL`.
    static var channel: Int {
        ProcessInfo.processInfo.environment["MEMORY_TEST_CHANNEL"].flatMap(Int.init) ?? 99
    }

    /// Writes `frequency`/`mode` to the scratch channel, reads it back,
    /// then clears it.
    static func writeReadClear(_ rig: RigController, frequency: UInt64, mode: Mode) async throws {
        let number = channel
        print("\n💾 Test: memory channel \(number) write, read back, clear")
        try await rig.setMemoryChannel(MemoryChannel(number: number, frequency: frequency, mode: mode))
        let readBack: MemoryChannel
        do {
            readBack = try await rig.getMemoryChannel(number)
        } catch {
            try? await rig.clearMemoryChannel(number)
            throw error
        }
        print("   Read back: \(readBack.frequency) Hz \(readBack.mode.rawValue)")
        #expect(readBack.frequency == frequency)
        #expect(readBack.mode == mode)
        try await rig.clearMemoryChannel(number)
        print("   ✓ Channel \(number) cleared\n")
    }
}
