import Foundation
import Testing
@testable import RigControl

/// Bench diagnostic for the IC-9700 failure of 2026-12-09: `pttControl` read
/// PTT on right after `setPTT(false)`. Logs every CI-V frame, with its time
/// from the unkey write, while it unkeys and reads PTT after 0, 10, 20, 50 and
/// 100 ms, then polls until the radio reports receive. It shows whether the
/// `1C 00 01` that `isPTTEnabled()` returned was the radio's answer to the read
/// (the radio still reporting transmit just after acknowledging the unkey) or
/// a frame left over from an earlier exchange.
///
/// Keys the transmitter five times for about 300 ms each, at 5% power in FM.
///
/// ```bash
/// IC9700_SERIAL_PORT=/dev/cu.usbserial-XXXX IC9700_PTT_DIAG=1 \
///   swift test --filter IC9700PTTReadbackDiagnostic
/// ```
@Suite(.serialized,
       .enabled(if: ProcessInfo.processInfo.environment["IC9700_SERIAL_PORT"] != nil
                    && ProcessInfo.processInfo.environment["IC9700_PTT_DIAG"] != nil,
                "Set IC9700_SERIAL_PORT and IC9700_PTT_DIAG"))
struct IC9700PTTReadbackDiagnostic {

    @Test func readPTTAfterUnkey() async throws {
        let port = try #require(ProcessInfo.processInfo.environment["IC9700_SERIAL_PORT"])
        let radio = RadioDefinition.Icom.ic9700(civAddress: nil)
        let serial = IOKitSerialPort(configuration: RigController.buildSerialConfiguration(
            radio: radio, path: port, baudRateOverride: nil))
        let wire = FrameLoggingTransport(serial)
        let rig = try RigController(radio: radio, transport: wire)
        try await rig.connect()
        defer { Task { await rig.disconnect() } }

        guard HardwareTestHelpers.confirmPTTTest(radioName: "IC-9700") else { return }
        let originalPower = try await rig.power()
        let originalMode = try await rig.mode(vfo: .a, cached: false)
        try await rig.setPower(5)
        try await rig.setMode(.fm, vfo: .a)

        var summary: [String] = []
        for delay in [0, 10, 20, 50, 100] {
            try await rig.setPTT(true)
            let keyed = try await rig.isPTTEnabled()
            try await Task.sleep(for: .milliseconds(300))

            await wire.mark("unkey")
            try await rig.setPTT(false)
            if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
            let first = try await rig.isPTTEnabled()
            var reads = 1
            var still = first
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(2)
            while still, clock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
                still = try await rig.isPTTEnabled()
                reads += 1
            }
            if still { try? await rig.setPTT(false) }   // never leave it keyed
            let line = "delay \(delay) ms: keyed read=\(keyed) first read=\(first) "
                + "reads until RX=\(reads) \(still ? "STILL KEYED" : "")"
            summary.append(line)
            print("\n=== \(line)")
            for entry in await wire.takeLog() { print(entry) }
            #expect(!still, "Radio still reports transmit 2 s after the unkey")
            try await Task.sleep(for: .milliseconds(500))
        }

        try await rig.setPower(originalPower)
        try await rig.setMode(originalMode, vfo: .a)
        print("\n=== Summary")
        for line in summary { print(line) }
    }
}

/// Passes every call to `inner` and logs each frame written and read, with
/// its time in milliseconds from the last ``mark(_:)``.
actor FrameLoggingTransport: SerialTransport {
    private let inner: any SerialTransport
    private var log: [String] = []
    private var origin = ContinuousClock.now

    init(_ inner: any SerialTransport) { self.inner = inner }

    func mark(_ label: String) {
        log.removeAll()
        origin = ContinuousClock.now
        log.append("   +0.0 ms  -- \(label)")
    }

    func takeLog() -> [String] { defer { log.removeAll() }; return log }

    private func record(_ arrow: String, _ data: Data) {
        let elapsed = (ContinuousClock.now - origin).components
        let ms = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
        let hex = data.map { String(format: "%02x", $0) }.joined(separator: " ")
        log.append(String(format: "%7.1f ms  ", ms) + arrow + " " + hex)
    }

    var isOpen: Bool { get async { await inner.isOpen } }
    func open() async throws { try await inner.open() }
    func close() async { await inner.close() }
    func flush() async throws { record("flush", Data()); try await inner.flush() }
    func setDTR(_ enabled: Bool) async throws { try await inner.setDTR(enabled) }
    func setRTS(_ enabled: Bool) async throws { try await inner.setRTS(enabled) }

    func write(_ data: Data) async throws {
        record("->", data)
        try await inner.write(data)
    }

    func read(timeout: TimeInterval) async throws -> Data {
        let data = try await inner.read(timeout: timeout)
        record("<-", data)
        return data
    }

    func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
        do {
            let data = try await inner.readUntil(terminator: terminator, timeout: timeout)
            record("<-", data)
            return data
        } catch {
            record("<- \(error)", Data())
            throw error
        }
    }
}
