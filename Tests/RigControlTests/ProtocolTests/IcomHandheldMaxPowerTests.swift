import Foundation
import Testing
@testable import RigControl

/// `RigCapabilities.maxPower` is rated watts on every radio, including the
/// `.percentage` Icom handhelds. Through v1.5.0 the D-STAR handhelds said
/// 100, so the rigctld bridge advertised a 100 W TX range (`\dump_state`)
/// and `Max power: 100 W` (`\dump_caps`) for 5 W radios.
@Suite struct IcomHandheldMaxPowerTests {

    static let handhelds: [RadioDefinition] = [
        .Icom.id31(), .Icom.id51(), .Icom.id52(), .Icom.id52Plus(), .Icom.ic92D(),
    ]

    private func handler(_ radio: RadioDefinition) async throws -> RigctldCommandHandler {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        return RigctldCommandHandler(rigController: rig)
    }

    @Test(arguments: handhelds)
    func handheldIsRatedFiveWattsAndStillTakesPercent(_ radio: RadioDefinition) {
        #expect(radio.capabilities.maxPower == 5, "\(radio.fullName)")
        #expect(radio.capabilities.powerUnits == .percentage, "\(radio.fullName)")
    }

    @Test(arguments: handhelds)
    func dumpStateTXRangeTopsOutAtFiveWatts(_ radio: RadioDefinition) async throws {
        let lines = try await handler(radio).handle(.dumpState).data
        let terminators = lines.indices.filter { lines[$0] == "0 0 0 0 0 0 0" }
        try #require(terminators.count >= 2)
        let txLines = lines[(terminators[0] + 1)..<terminators[1]]
        #expect(!txLines.isEmpty)
        for line in txLines {
            let fields = line.split(separator: " ")
            #expect(fields[4] == "5000", "\(radio.fullName): \(line)")
        }
    }

    @Test func dumpCapsReportsFiveWatts() async throws {
        let lines = try await handler(.Icom.id51()).handle(.dumpCapabilities).data
        #expect(lines.contains("Max power: 5 W"))
    }

    /// power2mW for these models comes from Hamlib's tx_range table, not
    /// `maxPower`, so the capability change does not move it. The ID-51
    /// keeps Hamlib's W(50) (id51.c:156 at 814b01163) for byte parity.
    @Test func power2mWStillFollowsHamlibTable() async throws {
        let id52 = try await handler(.Icom.id52())
        #expect(await id52.handle(.power2mW(power: 1.0, frequency: 146_520_000, mode: "FM")).data == ["5000"])
        let id51 = try await handler(.Icom.id51())
        #expect(await id51.handle(.power2mW(power: 1.0, frequency: 146_520_000, mode: "FM")).data == ["50000"])
    }
}
