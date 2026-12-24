import Foundation
import RigControl

// Example: Basic rig control with IC-9700
//
// This example demonstrates how to:
// - Connect to a radio
// - Set frequency and mode
// - Control PTT
// - Read radio state

@main
struct BasicUsageExample {
    static func main() async {
        // Configure your radio connection
        let serialPort = "/dev/cu.IC9700"  // Change to your serial port
        let baudRate = 115200

        print("SwiftRigControl - Basic Usage Example")
        print("==========================================\n")

        do {
            // Create rig controller
            print("Creating rig controller for IC-9700...")
            let rig = try RigController(
                radio: .Icom.ic9700(),
                connection: .serial(path: serialPort, baudRate: baudRate)
            )

            // Connect to radio
            print("Connecting to radio at \(serialPort)...")
            try await rig.connect()
            print("✓ Connected to \(await rig.radioName)\n")

            // Display radio capabilities
            let caps = await rig.capabilities
            print("Radio Capabilities:")
            print("  - Has VFO B: \(caps.hasVFOB)")
            print("  - Has Split: \(caps.hasSplit)")
            print("  - Power Control: \(caps.powerControl)")
            print("  - Max Power: \(caps.maxPower)W")
            print("  - Dual Receiver: \(caps.hasDualReceiver)")
            print("")

            // Read current state
            print("Reading current radio state...")
            let currentFreq = try await rig.frequency(vfo: .a)
            let currentMode = try await rig.mode(vfo: .a)
            print("✓ Current frequency: \(formatFrequency(currentFreq))")
            print("✓ Current mode: \(currentMode)\n")

            // Set frequency to the 2m SSB calling frequency (the IC-9700
            // has no HF coverage)
            print("Setting frequency to 144.200 MHz (2m SSB calling)...")
            try await rig.setFrequency(144_200_000, vfo: .a)
            print("✓ Frequency set\n")

            // Set mode to USB
            print("Setting mode to USB...")
            try await rig.setMode(.usb, vfo: .a)
            print("✓ Mode set\n")

            // Verify settings
            print("Verifying settings...")
            let newFreq = try await rig.frequency(vfo: .a)
            let newMode = try await rig.mode(vfo: .a)
            print("✓ Frequency: \(formatFrequency(newFreq))")
            print("✓ Mode: \(newMode)\n")

            // PTT test (brief key)
            print("Testing PTT control (will key for 1 second)...")
            print("WARNING: Make sure your antenna is connected!")
            try await Task.sleep(nanoseconds: 2_000_000_000) // 2 second delay

            try await rig.setPTT(true)
            print("✓ PTT ON")

            try await Task.sleep(nanoseconds: 1_000_000_000) // 1 second

            try await rig.setPTT(false)
            print("✓ PTT OFF\n")

            // Power control (if supported)
            // `power()` / `setPower(_:)` take percent (0-100) on Icom and
            // Xiegu, and watts (0-maxPower) elsewhere; see `powerUnits`.
            if caps.powerControl {
                let unit: String
                let half: Int
                switch caps.powerUnits {
                case .percentage: unit = "%"; half = 50
                case .watts(let max): unit = "W"; half = max / 2
                }

                print("Reading RF power level...")
                let power = try await rig.power()
                print("✓ Current power: \(power)\(unit)\n")

                print("Setting power to \(half)\(unit)...")
                try await rig.setPower(half)
                print("✓ Power set\n")

                // Read back
                let newPower = try await rig.power()
                print("✓ Verified power: \(newPower)\(unit)\n")
            }

            // Disconnect
            print("Disconnecting...")
            await rig.disconnect()
            print("✓ Disconnected\n")

            print("Example completed successfully!")

        } catch RigError.notConnected {
            print("❌ Error: Radio is not connected")
        } catch RigError.timeout {
            print("❌ Error: Radio did not respond - check cable and power")
        } catch RigError.serialPortError(let message) {
            print("❌ Serial port error: \(message)")
            print("   Make sure the port '\(serialPort)' exists and is accessible")
        } catch RigError.commandFailed(let reason) {
            print("❌ Command failed: \(reason)")
        } catch {
            print("❌ Unexpected error: \(error)")
        }
    }

    // Helper function to format frequency
    static func formatFrequency(_ hz: UInt64) -> String {
        let mhz = Double(hz) / 1_000_000.0
        return String(format: "%.6f MHz", mhz)
    }
}
