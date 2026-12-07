import Foundation
import Testing
@testable import RigControl

/// Runs `FakeIcomRadio` as a stand-alone server for `Scripts/hamlib-icom-lan-diff.py`,
/// so Hamlib's `rigctl` and `HamlibDiffClient` talk to the same simulator.
/// Skipped unless `ICOM_LAN_FAKE_PORTFILE` is set, so a normal `swift test` does nothing here.
///
/// Environment:
/// - `ICOM_LAN_FAKE_PORTFILE`: where to write `{"controlPort": N}` once listening.
/// - `ICOM_LAN_FAKE_STOPFILE`: serve until this file exists (at most 180 s).
/// - `ICOM_LAN_FAKE_DUMP`: where to write every packet received, per socket, as hex.
/// - `ICOM_LAN_FAKE_MODEL` / `ICOM_LAN_FAKE_CIV`: advertised name (default IC-9700) and CI-V address in hex (default A2).
@Suite struct IcomLANFakeServer {
    private static let environment = ProcessInfo.processInfo.environment

    @Test(.enabled(if: IcomLANFakeServer.environment["ICOM_LAN_FAKE_PORTFILE"] != nil))
    func serve() async throws {
        let environment = Self.environment
        let portFile = try #require(environment["ICOM_LAN_FAKE_PORTFILE"])
        let stopFile = environment["ICOM_LAN_FAKE_STOPFILE"] ?? portFile + ".stop"
        let name = environment["ICOM_LAN_FAKE_MODEL"] ?? "IC-9700"
        let civ = environment["ICOM_LAN_FAKE_CIV"].flatMap { UInt8($0, radix: 16) } ?? 0xA2

        let radio = try FakeIcomRadio()
        radio.advertised = [.init(name: name, civAddress: civ)]
        radio.frequencyHz = 144_200_000
        // Idles are timing noise for a wire comparison; the harness masks them anyway.
        radio.sendsIdles = false
        radio.start()
        try Data("{\"controlPort\": \(radio.controlPort)}".utf8).write(to: URL(fileURLWithPath: portFile))

        let deadline = ContinuousClock.now.advanced(by: .seconds(180))
        while !FileManager.default.fileExists(atPath: stopFile), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }

        let log = radio.log
        func hex(_ packets: [[UInt8]]) -> [String] { packets.map { $0.map { String(format: "%02x", $0) }.joined() } }
        let dump: [String: Any] = [
            "control": hex(log.controlPackets), "civ": hex(log.civPackets), "audio": hex(log.audioPackets),
            "civFrames": hex(log.civFrames),
        ]
        if let path = environment["ICOM_LAN_FAKE_DUMP"] {
            try JSONSerialization.data(withJSONObject: dump).write(to: URL(fileURLWithPath: path))
        }
        radio.stop()
    }
}
