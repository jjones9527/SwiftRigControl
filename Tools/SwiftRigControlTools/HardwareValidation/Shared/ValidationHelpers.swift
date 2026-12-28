import Foundation
import RigControl

/// Shared utilities for hardware validation tools
///
/// CRITICAL: This module uses ONLY public APIs from RigControl.
/// It is designed for standalone executables that beta testers will run.
public enum ValidationHelpers {

    // MARK: - Serial Port Discovery

    /// Lists available serial ports on macOS
    public static func listSerialPorts() -> [String] {
        let fileManager = FileManager.default
        let devPath = "/dev"

        guard let contents = try? fileManager.contentsOfDirectory(atPath: devPath) else {
            return []
        }

        // Filter for common serial port patterns (cu.* for dial-out)
        let serialPorts = contents
            .filter { $0.hasPrefix("cu.") }
            .map { "/dev/\($0)" }
            .sorted()

        return serialPorts
    }

    /// Exits with status 2 if the tool was given any command-line argument.
    ///
    /// For validators configured only by environment variables: they used to
    /// ignore their arguments, so `K2Validator --stop-bits 1` ran at the
    /// default 8-N-2 (the RigctldEmulator failure on the 2026-12-27 bench).
    /// Call it first in `main`, before any port is opened.
    ///
    /// - Parameter configuration: What configures the tool instead, for the
    ///   message (e.g. "K2_SERIAL_PORT and K2_STOP_BITS").
    public static func refuseArguments(configuration: String) {
        let arguments = CommandLine.arguments
        guard arguments.count > 1 else { return }
        let tool = URL(fileURLWithPath: arguments[0]).lastPathComponent
        FileHandle.standardError.write(Data("""
            \(tool): unexpected argument \(arguments[1]); this tool takes no arguments.
            Configure it with \(configuration).

            """.utf8))
        Foundation.exit(2)
    }

    /// Gets serial port from environment variable or exits with helpful message
    public static func getRequiredSerialPort(environmentKey: String, radioName: String) -> String {
        if let port = ProcessInfo.processInfo.environment[environmentKey] {
            return port
        }

        // No environment variable - show helpful message
        print("\n❌ Serial port not configured\n")
        print("Set the \(environmentKey) environment variable:")
        print("  export \(environmentKey)=\"/dev/cu.usbserial-XXXX\"\n")

        let ports = listSerialPorts()
        if !ports.isEmpty {
            print("Available serial ports:")
            for port in ports {
                print("  \(port)")
            }
            print()
        }

        print("Example:")
        print("  export \(environmentKey)=\"\(ports.first ?? "/dev/cu.usbserial-0000")\"")
        print("  swift run \(radioName)Validator\n")

        Foundation.exit(1)
    }

    // MARK: - Formatting

    /// Formats frequency for display
    public static func formatFrequency(_ hz: UInt64) -> String {
        if hz >= 1_000_000_000 {
            let ghz = Double(hz) / 1_000_000_000.0
            return String(format: "%.6f GHz", ghz)
        } else if hz >= 1_000_000 {
            let mhz = Double(hz) / 1_000_000.0
            return String(format: "%.6f MHz", mhz)
        } else {
            let khz = Double(hz) / 1_000.0
            return String(format: "%.3f kHz", khz)
        }
    }

    // MARK: - Radio State Management

    /// Saves and restores radio state for safe testing
    public struct RadioState {
        public let frequency: UInt64
        public let mode: Mode
        public let power: Int?

        /// Saves current radio state
        public static func save(from rig: RigController) async throws -> RadioState {
            let frequency = try await rig.frequency(vfo: .a, cached: false)
            let mode = try await rig.mode(vfo: .a, cached: false)

            var power: Int?
            let capabilities = await rig.capabilities
            if capabilities.powerControl {
                power = try? await rig.power()
            }

            return RadioState(frequency: frequency, mode: mode, power: power)
        }

        /// Restores saved radio state
        public func restore(to rig: RigController) async throws {
            try await rig.setFrequency(frequency, vfo: .a)
            try await rig.setMode(mode, vfo: .a)

            if let power = power {
                try? await rig.setPower(power)
            }
        }

        /// Prints current state
        public func print() {
            Swift.print("   Frequency: \(ValidationHelpers.formatFrequency(frequency))")
            Swift.print("   Mode: \(mode.rawValue)")
            if let power = power {
                Swift.print("   Power: \(power)W")
            }
        }
    }

    // MARK: - PTT Safety

    /// Environment variable that confirms PTT steps without a prompt. It must
    /// name the radio (`RIGCONTROL_PTT_CONFIRM=IC-7600`, or a comma list), so
    /// one export cannot key every radio on the bench; there is no `all`.
    /// The same variable the `swift test` hardware suites read.
    public static let pttConfirmKey = "RIGCONTROL_PTT_CONFIRM"

    /// Environment variable that answers "yes" to an operator observation
    /// ("did the radio transmit?") for the named radios.
    public static let observationConfirmKey = "RIGCONTROL_PTT_OBSERVED"

    /// Whether `value` (a comma-separated list of radio names) names
    /// `radioName`. Case, spaces and hyphens are ignored.
    ///
    /// - Parameters:
    ///   - radioName: The radio under test.
    ///   - value: The environment variable's value, if set.
    /// - Returns: `true` when one entry is the radio's name.
    public static func environmentNames(_ radioName: String, in value: String?) -> Bool {
        guard let value else { return false }
        func normalized(_ name: String) -> String {
            name.uppercased().filter { $0 != "-" && $0 != " " }
        }
        let wanted = normalized(radioName)
        guard !wanted.isEmpty else { return false }
        return value.split(separator: ",").contains { normalized(String($0)) == wanted }
    }

    /// Asks the operator whether they saw something on the radio.
    ///
    /// ``observationConfirmKey`` naming `radioName` answers "yes" without a
    /// prompt, and says so.
    ///
    /// - Parameters:
    ///   - question: What the operator should have seen.
    ///   - radioName: The radio under test.
    /// - Returns: `true` for "y"/"yes" or the environment.
    public static func confirmObservation(_ question: String, radioName: String) -> Bool {
        print("   \(question) (y/N): ", terminator: "")
        fflush(stdout)
        if environmentNames(radioName, in: ProcessInfo.processInfo.environment[observationConfirmKey]) {
            print("\n   ✓ Answered yes by the environment (\(observationConfirmKey)), not at the keyboard")
            return true
        }
        let input = readLine()?.lowercased().trimmingCharacters(in: .whitespaces)
        return input == "y" || input == "yes"
    }

    /// Confirms PTT test with user for safety.
    ///
    /// ``pttConfirmKey`` naming `radioName` confirms without a prompt.
    public static func confirmPTTTest(radioName: String, frequency: UInt64, power: Int) -> Bool {
        print("\n⚠️  PTT TEST WARNING")
        print(String(repeating: "=", count: 70))
        print("Radio: \(radioName)")
        print("Frequency: \(formatFrequency(frequency))")
        print("Power: \(power)W")
        print()
        print("This test will key your transmitter.")
        print()
        print("IMPORTANT:")
        print("  • Ensure a dummy load or antenna is connected")
        print("  • Verify the frequency and power settings above")
        print("  • Check your antenna tuner if using one")
        print()
        if environmentNames(radioName, in: ProcessInfo.processInfo.environment[pttConfirmKey]) {
            print("✓ PTT test confirmed by the environment (\(pttConfirmKey) names \(radioName)), proceeding...\n")
            return true
        }
        print("Continue with PTT test? (y/N, or set \(pttConfirmKey)=\(radioName)): ", terminator: "")
        fflush(stdout)

        guard let input = readLine()?.lowercased().trimmingCharacters(in: .whitespaces),
              input == "y" || input == "yes" else {
            print("⏭  Skipping PTT test\n")
            return false
        }

        print("✓ PTT test confirmed, proceeding...\n")
        return true
    }

    // MARK: - Test Reporting

    /// Tracks and reports test results
    public struct TestReport {
        public var passed: Int = 0
        public var failed: Int = 0
        public var skipped: Int = 0
        public var errors: [(test: String, error: String)] = []

        public init() {}

        public mutating func recordPass() {
            passed += 1
        }

        public mutating func recordFailure(_ testName: String, error: String) {
            failed += 1
            errors.append((test: testName, error: error))
        }

        public mutating func recordSkip(_ testName: String) {
            skipped += 1
        }

        public func printSummary(radioName: String) {
            print("\n" + String(repeating: "=", count: 70))
            print("Test Summary for \(radioName)")
            print(String(repeating: "=", count: 70))
            print("✅ Passed:  \(passed)")
            print("❌ Failed:  \(failed)")
            print("⏭️  Skipped: \(skipped)")
            print("📊 Total:   \(passed + failed + skipped)")
            print(String(repeating: "=", count: 70))

            if failed + passed > 0 {
                let successRate = Double(passed) / Double(passed + failed) * 100
                print("Success Rate: \(String(format: "%.1f", successRate))%")
                print(String(repeating: "=", count: 70))
            }

            if !errors.isEmpty {
                print("\nFailure Details:")
                for (test, error) in errors {
                    print("  ❌ \(test): \(error)")
                }
                print(String(repeating: "=", count: 70))
            }

            print()
        }

        public var exitCode: Int32 {
            return failed == 0 ? 0 : 1
        }
    }

    // MARK: - Output Formatting

    /// Prints a section header
    public static func printHeader(_ title: String) {
        print("\n" + String(repeating: "=", count: 70))
        print(title)
        print(String(repeating: "=", count: 70) + "\n")
    }

    /// Prints a test section
    public static func printTestSection(_ title: String, icon: String = "📡") {
        print("\(icon) \(title)")
    }

    /// Prints a success message
    public static func printSuccess(_ message: String) {
        print("   ✓ \(message)")
    }

    /// Prints an error message
    public static func printError(_ message: String) {
        print("   ❌ \(message)")
    }

    /// Prints a warning message
    public static func printWarning(_ message: String) {
        print("   ⚠️  \(message)")
    }

    /// Prints an info message
    public static func printInfo(_ message: String) {
        print("   \(message)")
    }
}
