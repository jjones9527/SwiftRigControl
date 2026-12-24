import Foundation
import Testing
@testable import RigControl

/// Common helpers and utilities for hardware tests
enum HardwareTestHelpers {

    /// Lists available serial ports on macOS
    static func listSerialPorts() -> [String] {
        let fileManager = FileManager.default
        let devPath = "/dev"

        guard let contents = try? fileManager.contentsOfDirectory(atPath: devPath) else {
            return []
        }

        // Filter for common serial port patterns
        let serialPorts = contents
            .filter { $0.hasPrefix("cu.") }
            .map { "/dev/\($0)" }
            .sorted()

        return serialPorts
    }

    /// Displays available serial ports for user selection
    static func promptForSerialPort(radioName: String) -> String? {
        let ports = listSerialPorts()

        guard !ports.isEmpty else {
            print("❌ No serial ports found")
            return nil
        }

        print("\n📡 Available Serial Ports for \(radioName):")
        print("==========================================")
        for (index, port) in ports.enumerated() {
            print("  \(index + 1). \(port)")
        }
        print("  0. Skip test")
        print()
        print("Enter port number (or set environment variable):")

        guard let input = readLine(),
              let choice = Int(input),
              choice > 0,
              choice <= ports.count else {
            return nil
        }

        return ports[choice - 1]
    }

    /// Gets serial port from environment or prompts user
    static func getSerialPort(environmentKey: String, radioName: String, interactive: Bool = false) -> String? {
        // First try environment variable
        if let port = ProcessInfo.processInfo.environment[environmentKey] {
            print("✓ Using serial port from environment: \(port)")
            return port
        }

        // If interactive mode, prompt user
        if interactive {
            return promptForSerialPort(radioName: radioName)
        }

        return nil
    }

    /// Formats frequency in MHz
    static func formatFrequency(_ hz: UInt64) -> String {
        let mhz = Double(hz) / 1_000_000.0
        return String(format: "%.6f MHz", mhz)
    }

    // MARK: - Operator confirmation

    /// Environment variable that confirms the PTT tests without a prompt.
    ///
    /// It must name the radio (`RIGCONTROL_PTT_CONFIRM=IC-7600`, or a comma
    /// list such as `IC-7600,K2`), so one export cannot key every radio on
    /// the bench. There is deliberately no `all`. Under `swift test` over ssh
    /// stdin is closed and the prompt can never be answered.
    static let pttConfirmKey = "RIGCONTROL_PTT_CONFIRM"

    /// Environment variable that answers "yes" to an operator observation
    /// (`confirmObservation(_:radioName:)`) for the named radios. Same
    /// format as ``pttConfirmKey``.
    static let observationConfirmKey = "RIGCONTROL_PTT_OBSERVED"

    /// Whether `value` (a comma-separated list of radio names) names
    /// `radioName`. Case, spaces and hyphens are ignored, so `ic7600`
    /// matches `IC-7600`; `IC-970` does not match `IC-9700`.
    static func environmentNames(_ radioName: String, in value: String?) -> Bool {
        guard let value else { return false }
        func normalized(_ name: String) -> String {
            name.uppercased().filter { $0 != "-" && $0 != " " }
        }
        let wanted = normalized(radioName)
        guard !wanted.isEmpty else { return false }
        return value.split(separator: ",").contains { normalized(String($0)) == wanted }
    }

    /// Asks the operator whether they saw something on the radio, for checks
    /// CAT readback cannot make (RF on a wattmeter, relays clicking).
    ///
    /// ``observationConfirmKey`` naming `radioName` answers "yes" without a
    /// prompt; the answer is printed as coming from the environment.
    ///
    /// - Parameters:
    ///   - question: What the operator should have seen.
    ///   - radioName: The radio under test, matched against the environment.
    /// - Returns: `true` only for an explicit "y" or "yes", or the environment.
    static func confirmObservation(_ question: String, radioName: String) -> Bool {
        print("\n👀 \(question) (y/N):")
        if environmentNames(radioName, in: ProcessInfo.processInfo.environment[observationConfirmKey]) {
            print("✓ Answered yes by the environment (\(observationConfirmKey)), not at the keyboard")
            return true
        }
        guard let input = readLine()?.lowercased() else { return false }
        return input == "y" || input == "yes"
    }

    /// Confirms a PTT test with the operator (for safety).
    ///
    /// ``pttConfirmKey`` naming `radioName` confirms without a prompt.
    /// Otherwise the operator is asked on stdin; no answer (stdin closed)
    /// is a "no".
    ///
    /// - Parameter radioName: The radio under test.
    /// - Returns: Whether the test may key the transmitter.
    static func confirmPTTTest(radioName: String) -> Bool {
        print("\n⚠️  PTT TEST WARNING")
        print("==========================================")
        print("Radio: \(radioName)")
        print()
        print("This test will key your transmitter for approximately 500ms.")
        print()
        print("IMPORTANT:")
        print("  • Ensure a dummy load or antenna is connected")
        print("  • Set power to minimum (5-10W recommended)")
        print("  • Check your antenna tuner if using one")
        print()
        if environmentNames(radioName, in: ProcessInfo.processInfo.environment[pttConfirmKey]) {
            print("✓ PTT test confirmed by the environment (\(pttConfirmKey) names \(radioName)), proceeding...")
            return true
        }
        print("Continue with PTT test? (y/N, or set \(pttConfirmKey)=\(radioName)):")

        guard let input = readLine()?.lowercased(),
              input == "y" || input == "yes" else {
            print("⏭  Skipping PTT test")
            return false
        }

        print("✓ PTT test confirmed, proceeding...")
        return true
    }

    /// Confirms a PTT test, or ends the test as skipped.
    ///
    /// A declined or unanswered confirmation must not count as a pass: the
    /// test is cancelled (Swift Testing reports it as skipped), or, on a
    /// toolchain without `Test.cancel` (before Swift 6.3), fails with
    /// ``PTTNotConfirmed`` so the run shows it.
    ///
    /// - Parameter radioName: The radio under test.
    /// - Throws: The cancellation that ends the test when not confirmed.
    static func requirePTTConfirmation(radioName: String) throws {
        guard !confirmPTTTest(radioName: radioName) else { return }
        let reason = "PTT test not confirmed: answer y, or set \(pttConfirmKey)=\(radioName)"
        print("SKIPPED: \(reason)")
        #if compiler(>=6.3)
        try Test.cancel(Comment(rawValue: reason))
        #else
        throw PTTNotConfirmed(description: reason)
        #endif
    }

    /// Ends a PTT test that was not confirmed, on toolchains without
    /// `Test.cancel`.
    struct PTTNotConfirmed: Error, CustomStringConvertible {
        let description: String
    }

    /// Saves current radio state before testing
    struct RadioState {
        let frequency: UInt64
        let mode: Mode
        let power: Int?

        static func save(from rig: RigController) async throws -> RadioState {
            let frequency = try await rig.frequency(vfo: .a, cached: false)
            let mode = try await rig.mode(vfo: .a, cached: false)

            var power: Int?
            let capabilities = await rig.capabilities
            if capabilities.powerControl {
                power = try? await rig.power()
            }

            return RadioState(frequency: frequency, mode: mode, power: power)
        }

        func restore(to rig: RigController) async throws {
            try await rig.setFrequency(frequency, vfo: .a)
            try await rig.setMode(mode, vfo: .a)

            if let power = power {
                try? await rig.setPower(power)
            }
        }
    }

    /// Test result reporter
    struct TestReport {
        var passed: Int = 0
        var failed: Int = 0
        var skipped: Int = 0
        var errors: [String] = []

        mutating func recordPass(_ testName: String) {
            passed += 1
            print("  ✓ \(testName)")
        }

        mutating func recordFailure(_ testName: String, error: String) {
            failed += 1
            errors.append("\(testName): \(error)")
            print("  ✗ \(testName): \(error)")
        }

        mutating func recordSkip(_ testName: String, reason: String) {
            skipped += 1
            print("  ⏭  \(testName): \(reason)")
        }

        func printSummary(radioName: String) {
            print("\n" + String(repeating: "=", count: 50))
            print("Test Summary for \(radioName)")
            print(String(repeating: "=", count: 50))
            print("  Passed:  \(passed)")
            print("  Failed:  \(failed)")
            print("  Skipped: \(skipped)")
            print("  Total:   \(passed + failed + skipped)")

            if !errors.isEmpty {
                print("\nFailures:")
                for error in errors {
                    print("  • \(error)")
                }
            }

            print(String(repeating: "=", count: 50) + "\n")
        }
    }
}

