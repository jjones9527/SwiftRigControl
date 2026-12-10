import Foundation
import Testing
@testable import RigControl

/// Comprehensive hardware tests for Elecraft K2
///
/// The K2 is a high-performance HF QRP transceiver (0-15W) using text-based CAT protocol.
/// Known for excellent receiver performance and CW capabilities.
///
/// ## Running These Tests
///
/// ```bash
/// export K2_SERIAL_PORT="/dev/cu.usbserial-K2"
/// swift test --filter K2HardwareTests
/// ```
///
// Serialized: every test opens the same port (exclusive, TIOCEXCL), and
// the PTT tests prompt on stdin, so they cannot run in parallel.
@Suite(.serialized,
       .enabled(if: ProcessInfo.processInfo.environment["K2_SERIAL_PORT"] != nil,
                "Set K2_SERIAL_PORT environment variable"))
struct K2HardwareTests {
    var rig: RigController
    var savedState: HardwareTestHelpers.RadioState

    let radioName = "K2"

    // MARK: - Setup

    init() async throws {
        let port = try #require(ProcessInfo.processInfo.environment["K2_SERIAL_PORT"])

        print("\n" + String(repeating: "=", count: 60))
        print("Elecraft K2 Hardware Test Suite")
        print(String(repeating: "=", count: 60))
        print("Port: \(port)")
        print(String(repeating: "=", count: 60) + "\n")

        // K2_STOP_BITS=1 for USB-serial adapters that garble the K2's
        // 8-N-2 (Hamlib `-C stop_bits=1`); found on the 2026-12-09 bench.
        var k2Radio = RadioDefinition.Elecraft.k2
        if let bits = ProcessInfo.processInfo.environment["K2_STOP_BITS"].flatMap({ Int($0) }) {
            k2Radio = k2Radio.withSerialDefaults(.init(stopBits: bits))
        }
        rig = try RigController(
            radio: k2Radio,
            connection: .serial(path: port, baudRate: nil)
        )

        try await rig.connect()
        print("✓ Connected to Elecraft K2\n")

        savedState = try await HardwareTestHelpers.RadioState.save(from: rig)
        print("✓ Saved current radio state\n")
    }

    // MARK: - Basic Tests

    @Test func connection() async throws {
        print("📡 Test: Basic Connection")

        let freq = try await rig.frequency(vfo: .a, cached: false)
        let mode = try await rig.mode(vfo: .a, cached: false)

        print("   Current frequency: \(HardwareTestHelpers.formatFrequency(freq))")
        print("   Current mode: \(mode.rawValue)")

        #expect(freq > 0)
        print("   ✓ Basic communication verified\n")
    }

    // MARK: - Frequency Control Tests

    @Test func frequencyControl() async throws {
        print("🎛️  Test: Frequency Control")

        let testFrequencies: [(freq: UInt64, band: String)] = [
            (1_900_000, "160m"),
            (3_700_000, "80m"),
            (7_100_000, "40m"),
            (10_125_000, "30m"),
            (14_230_000, "20m"),
            (18_100_000, "17m"),
            (21_300_000, "15m"),
            (24_950_000, "12m"),
            (28_500_000, "10m")
        ]

        for (freq, band) in testFrequencies {
            print("   Testing \(band): \(HardwareTestHelpers.formatFrequency(freq))")
            try await rig.setFrequency(freq, vfo: .a)
            let actual = try await rig.frequency(vfo: .a, cached: false)
            #expect(actual == freq)
            print("   ✓ \(band) verified")
        }

        try await savedState.restore(to: rig)
        print("   ✓ All HF bands tested\n")
    }

    @Test func fineFrequencyControl() async throws {
        print("🎯 Test: Fine Frequency Control")

        let baseFreq: UInt64 = 14_200_000

        // Test 10 Hz steps (K2 has excellent frequency resolution)
        let offsets: [UInt64] = [0, 10, 50, 100, 500, 1000]

        for offset in offsets {
            let freq = baseFreq + offset
            print("   Setting \(HardwareTestHelpers.formatFrequency(freq))")
            try await rig.setFrequency(freq, vfo: .a)
            let actual = try await rig.frequency(vfo: .a, cached: false)
            #expect(actual == freq)
            print("   ✓ +\(offset) Hz verified")
        }

        try await savedState.restore(to: rig)
        print("   ✓ Fine frequency control verified\n")
    }

    // MARK: - Mode Control Tests

    @Test func modeControl() async throws {
        print("📻 Test: Mode Control")

        try await rig.setFrequency(14_200_000, vfo: .a)

        // The K2 has no AM or FM (Hamlib K2_MODES, k2.c). DATA-LSB/USB need
        // the RTTY option, so they are left out of the bench list.
        let modes: [Mode] = [.lsb, .usb, .cw, .cwR]

        for mode in modes {
            print("   Testing mode: \(mode.rawValue)")
            try await rig.setMode(mode, vfo: .a)
            let actual = try await rig.mode(vfo: .a, cached: false)
            #expect(actual == mode)
            print("   ✓ \(mode.rawValue) verified")
        }

        try await savedState.restore(to: rig)
        print("   ✓ All modes tested\n")
    }

    // MARK: - Power Control Tests

    @Test func qrpPowerControl() async throws {
        print("⚡ Test: QRP Power Control (0-15W)")

        let originalPower = try await rig.power()
        print("   Original power: \(originalPower)W")

        // K2 power range: 0-15W (QRP transceiver)
        let testPowers = [1, 3, 5, 10, 15]

        for targetPower in testPowers {
            print("   Setting power to \(targetPower)W")
            try await rig.setPower(targetPower)
            let actual = try await rig.power()

            // Allow ±2W tolerance for QRP levels
            #expect(
                abs(actual - targetPower) <= 2,
                "Power should be approximately \(targetPower)W, got \(actual)W"
            )
            print("   ✓ Power set to \(actual)W")
        }

        try await rig.setPower(originalPower)
        print("   ✓ QRP power control verified\n")
    }

    // MARK: - VFO Tests

    @Test func vfoControl() async throws {
        print("🔀 Test: VFO A/B Control")

        let freqA: UInt64 = 14_230_000
        let freqB: UInt64 = 14_300_000

        print("   Setting VFO A to \(HardwareTestHelpers.formatFrequency(freqA))")
        try await rig.setFrequency(freqA, vfo: .a)

        print("   Setting VFO B to \(HardwareTestHelpers.formatFrequency(freqB))")
        try await rig.setFrequency(freqB, vfo: .b)

        let actualA = try await rig.frequency(vfo: .a, cached: false)
        let actualB = try await rig.frequency(vfo: .b, cached: false)

        #expect(actualA == freqA)
        #expect(actualB == freqB)

        print("   ✓ VFO A: \(HardwareTestHelpers.formatFrequency(actualA))")
        print("   ✓ VFO B: \(HardwareTestHelpers.formatFrequency(actualB))")
        print("   ✓ VFO control verified\n")

        try await savedState.restore(to: rig)
    }

    // MARK: - Split Operation

    @Test func splitOperation() async throws {
        print("🔊 Test: Split Operation")

        try await rig.setFrequency(14_195_000, vfo: .a)
        try await rig.setFrequency(14_225_000, vfo: .b)

        print("   Enabling split")
        try await rig.setSplit(true)
        let enabled = try await rig.isSplitEnabled()
        #expect(enabled)
        print("   ✓ Split enabled")

        print("   Disabling split")
        try await rig.setSplit(false)
        let disabled = try await rig.isSplitEnabled()
        #expect(!disabled)
        print("   ✓ Split disabled\n")

        try await savedState.restore(to: rig)
    }

    // MARK: - RIT/XIT Tests

    @Test func ritControl() async throws {
        print("🎚️  Test: RIT (Receiver Incremental Tuning)")

        // The K2 switches RIT over CAT but takes no offset: KIO2 rev E has
        // only RU/RD (10 Hz steps) and RC, and the offset otherwise follows
        // the RIT knob. setRIT ignores the offset on the K2, as Hamlib does
        // (`rigctl -m 2021 J 500` reads back the knob's value).
        print("   Enabling RIT")
        try await rig.setRIT(RITXITState(enabled: true, offset: 0))

        var ritState = try await rig.getRIT()
        #expect(ritState.enabled)
        print("   ✓ RIT enabled (offset \(ritState.offset) Hz from the knob)")

        print("   Disabling RIT")
        try await rig.setRIT(RITXITState(enabled: false, offset: 0))

        ritState = try await rig.getRIT()
        #expect(!ritState.enabled)
        print("   ✓ RIT disabled\n")

        try await savedState.restore(to: rig)
    }

    @Test func xitControl() async throws {
        print("🎚️  Test: XIT (Transmitter Incremental Tuning)")

        // As for RIT, the K2 takes no XIT offset over CAT.
        print("   Enabling XIT")
        try await rig.setXIT(RITXITState(enabled: true, offset: 0))

        var xitState = try await rig.getXIT()
        #expect(xitState.enabled)
        print("   ✓ XIT enabled (offset \(xitState.offset) Hz from the knob)")

        print("   Disabling XIT")
        try await rig.setXIT(RITXITState(enabled: false, offset: 0))

        xitState = try await rig.getXIT()
        #expect(!xitState.enabled)
        print("   ✓ XIT disabled\n")

        try await savedState.restore(to: rig)
    }

    // MARK: - PTT Test

    @Test func pttControl() async throws {
        guard HardwareTestHelpers.confirmPTTTest(radioName: radioName) else {
            print("PTT test skipped by user")
            return
        }

        print("\n📡 Test: PTT Control")

        // TX works in SSB and RTTY only (KIO2 rev E, TX command); in CW the
        // K2 ignores it. SSB puts out RF only with mic audio, so the test
        // holds TX long enough for the operator to whistle and read the
        // wattmeter. Through 2026-12-09 it keyed silently for 0.5 s at 1 W
        // and nobody on the bench could see it.
        print("   Setting power to 5W, 14.200 MHz USB")
        try await rig.setPower(5)
        try await rig.setFrequency(14_200_000, vfo: .a)
        try await rig.setMode(.usb, vfo: .a)

        print("   ⚠️  Keying for 5 s in 2 seconds: whistle into the mic and watch the wattmeter")
        try await Task.sleep(for: .seconds(2))

        print("   🔴 PTT ON")
        try await rig.setPTT(true)

        let pttOn = try await rig.isPTTEnabled()
        #expect(pttOn)

        try await Task.sleep(for: .seconds(5))

        print("   ⚪ PTT OFF")
        try await rig.setPTT(false)

        let pttOff = try await rig.isPTTEnabled()
        #expect(!pttOff)

        #expect(HardwareTestHelpers.confirmObservation(
            "Did the K2 show TX, and the wattmeter show power while you whistled?"))

        print("   ✓ PTT control verified\n")

        try await savedState.restore(to: rig)
    }

    // MARK: - CW Tests (K2 Specialty)

    @Test func cwMode() async throws {
        print("📻 Test: CW Mode (K2 Specialty)")

        try await rig.setFrequency(14_050_000, vfo: .a)

        print("   Setting CW mode")
        try await rig.setMode(.cw, vfo: .a)
        let mode = try await rig.mode(vfo: .a, cached: false)
        #expect(mode == .cw)
        print("   ✓ CW mode verified")

        print("   Setting CW-R mode")
        try await rig.setMode(.cwR, vfo: .a)
        let modeR = try await rig.mode(vfo: .a, cached: false)
        #expect(modeR == .cwR)
        print("   ✓ CW-R mode verified\n")

        try await savedState.restore(to: rig)
    }

    // MARK: - Stress Tests

    @Test func rapidFrequencyChanges() async throws {
        print("⚡ Test: Rapid Frequency Changes")

        let startFreq: UInt64 = 14_000_000
        let iterations = 30

        print("   Performing \(iterations) rapid frequency changes...")

        let startTime = Date()

        for i in 0..<iterations {
            let freq = startFreq + UInt64(i * 10_000)
            try await rig.setFrequency(freq, vfo: .a)

            if (i + 1) % 10 == 0 {
                print("   Progress: \(i + 1)/\(iterations)")
            }
        }

        let duration = Date().timeIntervalSince(startTime)
        let avgTime = (duration / Double(iterations)) * 1000

        print("   Completed \(iterations) frequency changes in \(String(format: "%.2f", duration))s")
        print("   Average time per change: \(String(format: "%.1f", avgTime))ms")
        print("   ✓ Rapid frequency changes verified\n")

        try await savedState.restore(to: rig)
    }

    // MARK: - Band Edge Tests

    @Test func bandEdges() async throws {
        print("🎯 Test: Band Edge Frequencies")

        let bandEdges: [(low: UInt64, high: UInt64, band: String)] = [
            (1_800_000, 2_000_000, "160m"),
            (3_500_000, 4_000_000, "80m"),
            (7_000_000, 7_300_000, "40m"),
            (14_000_000, 14_350_000, "20m"),
            (21_000_000, 21_450_000, "15m"),
            (28_000_000, 29_700_000, "10m")
        ]

        for (low, high, band) in bandEdges {
            print("   Testing \(band) lower edge: \(HardwareTestHelpers.formatFrequency(low))")
            try await rig.setFrequency(low, vfo: .a)
            let actualLow = try await rig.frequency(vfo: .a, cached: false)
            #expect(actualLow == low)

            print("   Testing \(band) upper edge: \(HardwareTestHelpers.formatFrequency(high))")
            try await rig.setFrequency(high, vfo: .a)
            let actualHigh = try await rig.frequency(vfo: .a, cached: false)
            #expect(actualHigh == high)

            print("   ✓ \(band) edges verified")
        }

        try await savedState.restore(to: rig)
        print("   ✓ All band edges tested\n")
    }

    // MARK: - Signal Strength

    @Test func signalStrength() async throws {
        print("📊 Test: Signal Strength (S-Meter)")

        for i in 1...5 {
            let strength = try await rig.signalStrength()
            print("   Reading \(i): \(strength.description) (Raw: \(strength.raw))")

            #expect(strength.sUnits >= 0)
            #expect(strength.sUnits <= 9)

            try await Task.sleep(nanoseconds: 200_000_000)
        }

        print("   ✓ S-meter reading verified\n")
    }
}
