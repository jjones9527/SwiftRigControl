import Foundation
import RigControl
import ValidationHelpers

/// Hardware validation tool for the Icom ID-51A/E family (ID-51A Plus
/// verified 2026-12-10).
///
/// The ID-51 talks CI-V through its 2.5 mm DATA jack with the OPC-2350LU
/// cable, at 9600 baud and address 86h, and does not echo commands.
///
/// ## Usage
/// ```bash
/// export ID51_SERIAL_PORT="/dev/cu.usbserial-XXXX"
/// swift run ID51Validator
/// ```
///
/// Test 4 keys the transmitter for 3 seconds after a countdown and asks the
/// operator to confirm it: connect a dummy load first.
@main
struct ID51Validator {
    static func main() async {
        ValidationHelpers.refuseArguments(configuration: "ID51_SERIAL_PORT")
        // Line-buffered, so a log redirected to a file shows each step at once.
        setvbuf(stdout, nil, _IOLBF, 0)
        print("\n" + String(repeating: "=", count: 70))
        print("Icom ID-51 Hardware Validation")
        print(String(repeating: "=", count: 70) + "\n")

        guard let port = ProcessInfo.processInfo.environment["ID51_SERIAL_PORT"] else {
            print("❌ Set ID51_SERIAL_PORT environment variable")
            Foundation.exit(1)
        }
        print("Port: \(port)\nBaud: 9600, CI-V address 86h\n")

        var passed = 0
        var failed = 0
        do {
            let rig = try RigController(radio: .Icom.id51(), connection: .serial(path: port, baudRate: nil))
            try await rig.connect()
            print("✓ Connected to ID-51\n")
            let savedFrequency = try await rig.frequency(vfo: .a, cached: false)
            let savedMode = try await rig.mode(vfo: .a, cached: false)
            print("Saved: \(savedFrequency) Hz \(savedMode.rawValue)\n")

            // ── Test 1: Frequency ──
            print("📡 Test 1: Frequency Control")
            do {
                let target = savedFrequency + 25_000
                try await rig.setFrequency(target, vfo: .a)
                let readback = try await rig.frequency(vfo: .a, cached: false)
                try await rig.setFrequency(savedFrequency, vfo: .a)
                guard readback == target else { throw RigError.invalidResponse }
                print("   ✓ Set \(target) Hz, read \(readback) Hz; restored")
                print("   ✅ Frequency control: PASS\n"); passed += 1
            } catch {
                print("   ❌ Frequency control: FAIL — \(error)\n"); failed += 1
            }

            // ── Test 2: Mode ──
            print("📻 Test 2: Mode Control")
            do {
                for mode in [Mode.fm, savedMode] {
                    try await rig.setMode(mode, vfo: .a)
                    let readback = try await rig.mode(vfo: .a, cached: false)
                    guard readback == mode else { throw RigError.invalidResponse }
                    print("   ✓ \(mode.rawValue): set, read \(readback.rawValue)")
                }
                print("   ✅ Mode control: PASS\n"); passed += 1
            } catch {
                print("   ❌ Mode control: FAIL — \(error)\n"); failed += 1
                try? await rig.setMode(savedMode, vfo: .a)
            }

            // ── Test 3: Signal strength ──
            print("📊 Test 3: Signal Strength")
            do {
                let strength = try await rig.signalStrength(cached: false)
                print("   ✓ S-meter: \(strength)")
                print("   ✅ Signal strength: PASS\n"); passed += 1
            } catch {
                print("   ❌ Signal strength: FAIL — \(error)\n"); failed += 1
            }

            // ── Test 4: PTT (operator confirms) ──
            print("🔴 Test 4: PTT Control (dummy load; watch the TX indicator)")
            do {
                for n in stride(from: 5, to: 0, by: -1) {
                    print("   Keying in \(n)…"); try await Task.sleep(for: .seconds(1))
                }
                try await rig.setPTT(true)
                let keyed = try await rig.isPTTEnabled()
                try await Task.sleep(for: .seconds(3))
                try await rig.setPTT(false)
                var unkeyed = false
                for _ in 0..<20 where !unkeyed {
                    unkeyed = try await !rig.isPTTEnabled()
                    if !unkeyed { try await Task.sleep(for: .milliseconds(100)) }
                }
                print("   PTT read: keyed \(keyed), unkeyed \(unkeyed)")
                let seen = ValidationHelpers.confirmObservation(
                    "Did the radio transmit for about 3 s, then return to receive?", radioName: "ID-51")
                guard keyed, unkeyed, seen else { throw RigError.commandFailed("PTT not confirmed") }
                print("   ✅ PTT control: PASS\n"); passed += 1
            } catch {
                try? await rig.setPTT(false)
                print("   ❌ PTT control: FAIL — \(error)\n"); failed += 1
            }

            await rig.disconnect()
            print("✓ Disconnected")
        } catch {
            print("❌ Connection failed: \(error)")
            Foundation.exit(1)
        }

        print("\n" + String(repeating: "=", count: 70))
        print("Passed: \(passed)  Failed: \(failed)  Total: \(passed + failed)")
        print(String(repeating: "=", count: 70))
        Foundation.exit(failed == 0 ? 0 : 1)
    }
}
