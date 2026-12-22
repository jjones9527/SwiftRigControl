import Foundation
import Testing
@testable import RigControl

/// Hamlib's per-model RFPOWER check at 814b01163 (``HamlibRFPowerLimit``):
/// `check_level_param` (`misc.c:1131`) in `kenwood_set_level`
/// (`kenwood.c:4020`) and `newcat_set_level` (`newcat.c:4168`) refuses a
/// value under the model's `level_gran` minimum or over its maximum with
/// `-RIG_EINVAL` (RPRT -1); a model without RFPOWER in `has_set_level` gets
/// `-RIG_ENAVAIL` (RPRT -11). Before this, the bridge sent the value.
@Suite struct RFPowerHamlibLimitTests {

    private func make(_ radio: RadioDefinition, id: String? = nil)
        async throws -> (RigController, RigctldCommandHandler, MockSerialTransport)
    {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = await rig.rawProtocol.transport as! MockSerialTransport
        await mock.reset()
        if let id {
            await mock.setResponse(for: Data("ID;".utf8), response: Data("\(id);".utf8))
        }
        return (rig, RigctldCommandHandler(rigController: rig), mock)
    }

    /// Sends `L RFPOWER value` and returns the response and the `PC` writes.
    private func set(_ handler: RigctldCommandHandler, _ mock: MockSerialTransport, _ value: String)
        async -> (RigctldResponse, [String])
    {
        let before = await mock.recordedWrites.count
        let response = await handler.handle(.setLevel(name: "RFPOWER", value: value))
        let writes = await mock.recordedWrites.dropFirst(before).map { String(decoding: $0, as: UTF8.self) }
        return (response, writes.filter { $0.hasPrefix("PC") })
    }

    @Test func everyEntryIsACatalogRadioAndAgreesWithTheManifest() {
        let catalog = Set(RadioDefinition.allSupportedRadios.map(\.fullName))
        for (model, limit) in HamlibRFPowerLimit.byModel {
            #expect(catalog.contains(model), "\(model)")
            guard let manifest = HamlibLevelManifest.entries[model] else { continue }
            #expect(manifest.set.contains(.rfPower) == (limit != .unavailable), "\(model)")
        }
    }

    @Test func kenwoodRefusesUnderFivePercent() async throws {
        let (_, handler, mock) = try await make(.Kenwood.ts590SG, id: "ID023")
        for value in ["0", "0.02", "0.049", "-0.001", "1.001"] {
            let (response, writes) = await set(handler, mock, value)
            #expect(response.returnCode == .invalidParam, "L RFPOWER \(value)")
            #expect(writes.isEmpty, "L RFPOWER \(value)")
        }
        for (value, wire) in [("0.05", "PC005;"), ("1", "PC100;")] {
            let (response, writes) = await set(handler, mock, value)
            #expect(response.returnCode == .ok, "L RFPOWER \(value)")
            #expect(writes == [wire], "L RFPOWER \(value)")
        }
    }

    /// The TS-570D and TS-870S write `PC` without `check_level_param`
    /// (`ts570.c:379-383`, `ts870s.c:275-278`).
    @Test(arguments: [RadioDefinition.Kenwood.ts570D, .Kenwood.ts870S])
    func uncheckedKenwoodSendsLowValues(radio: RadioDefinition) async throws {
        let (_, handler, mock) = try await make(radio, id: "ID018")
        let (_, writes) = await set(handler, mock, "0.02")
        #expect(writes == ["PC002;"], "\(radio.fullName)")
    }

    @Test(arguments: ["Kenwood TS-450S", "Kenwood TS-850S", "Kenwood TS-950SDX"])
    func modelsWithoutHamlibRFPowerAreUnavailable(name: String) async throws {
        let radio = try #require(RadioDefinition.allSupportedRadios.first { $0.fullName == name })
        let (_, handler, mock) = try await make(radio)
        let (response, writes) = await set(handler, mock, "0.5")
        #expect(response.returnCode == .notSupported)
        #expect(writes.isEmpty)
    }

    /// Per-model newcat minimums, compared as `float`: 5/255 (0.0196) on the
    /// FT-450, 0.05 on the FT-891, 0.025 on the FTDX-101MP.
    @Test(arguments: [
        ("Yaesu FT-450", "0.0196", false), ("Yaesu FT-450", "0.02", true),
        ("Yaesu FT-891", "0.049", false), ("Yaesu FT-891", "0.05", true),
        ("Yaesu FTDX-101MP", "0.024", false), ("Yaesu FTDX-101MP", "0.025", true),
        ("Yaesu FT-891", "1.001", false),
    ])
    func newcatMinimumPerModel(name: String, value: String, accepted: Bool) async throws {
        let radio = try #require(RadioDefinition.allSupportedRadios.first { $0.fullName == name })
        let (_, handler, mock) = try await make(radio)
        let (response, writes) = await set(handler, mock, value)
        if accepted {
            #expect(writes.count == 1, "\(name) \(value)")
        } else {
            #expect(response.returnCode == .invalidParam, "\(name) \(value)")
            #expect(writes.isEmpty, "\(name) \(value)")
        }
    }

    @Test func checkComparesAsFloat() throws {
        // 5.0/255.0 as a float is 0.019607844; the double just below it
        // rounds to the same float and is accepted, as sscanf("%f") gives.
        try HamlibRFPowerLimit.check(5.0 / 255.0, model: "Yaesu FT-450")
        try HamlibRFPowerLimit.check(0.0196078431, model: "Yaesu FT-450")
        #expect(throws: RigError.self) { try HamlibRFPowerLimit.check(0.0196, model: "Yaesu FT-450") }
        // 0.05 parses to the same float as level_gran's .05.
        try HamlibRFPowerLimit.check(0.05, model: "Kenwood TS-2000")
        // Models without a Hamlib check accept anything.
        try HamlibRFPowerLimit.check(0, model: "Icom IC-7600")
    }

    /// `setPower` in watts keeps working below the Hamlib minimum; only the
    /// Hamlib-unit path and the bridge apply it.
    @Test func setPowerIsNotLimited() async throws {
        let (rig, _, mock) = try await make(.Kenwood.ts590SG, id: "ID023")
        try await rig.setPower(1)
        #expect(await mock.recordedWrites.contains(Data("PC001;".utf8)))
    }
}
