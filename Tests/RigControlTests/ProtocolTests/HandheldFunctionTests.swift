import Foundation
import Testing
@testable import RigControl

/// TONE/TSQL/LOCK/VOX on the Kenwood handheld and mobile families, Orion
/// LOCK and Yaesu CT0 tone functions, ported from Hamlib 49d0aeb.
@Suite struct HandheldFunctionTests {

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }
    // Field 5 = tone flag, 6 = ct flag (tmd710_fo, thd72 items 22/24).
    private let classic = "FO 1,0435000000,1,2,1,0,0,1,08,09,002,00600000,0"
    private let modern = "FO 0,0435000000,0000600000,A,B,4,0,2,0,0,1,1,1,2,08,09,002,3,CQCQCQ  ,1,42"

    @Test func tmToneTargetsTheControlBandAndPreservesTheRecord() async throws {
        let mock = MockTransport()
        let radio = TMFamilyCAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        let updated = "FO 1,0435000000,1,2,1,1,0,1,08,09,002,00600000,0"
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 1,1"))
        await mock.setResponse(for: Self.cr("FO 1"), response: Self.cr(classic))
        await mock.setResponse(for: Self.cr(updated), response: Self.cr(updated))
        try await radio.setFunction(.ctcssTone, enabled: true)
        #expect(await mock.recordedWrites == [Self.cr("BC"), Self.cr("FO 1"), Self.cr(updated)])
        await mock.setResponse(for: Self.cr("FO 1"), response: Self.cr(updated))
        #expect(try await radio.getFunction(.ctcssTone))
        #expect(!(try await radio.getFunction(.ctcssSquelch)))
    }

    @Test func tmLockUsesLK() async throws {
        let mock = MockTransport()
        let radio = TMFamilyCAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Self.cr("LK 1"), response: Self.cr("LK 1"))
        try await radio.setFunction(.lock, enabled: true)
        await mock.setResponse(for: Self.cr("LK"), response: Self.cr("LK 0"))
        #expect(!(try await radio.getFunction(.lock)))
        await mock.setResponse(for: Self.cr("LK"), response: Self.cr("LK"))
        await #expect(throws: RigError.self) { _ = try await radio.getFunction(.lock) }
    }

    @Test func thd72TsqlSetsItem24OnTheSelectedBand() async throws {
        let mock = MockTransport()
        let radio = THD72Protocol(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Self.cr("BC 1"), response: Self.cr("BC 1"))
        try await radio.selectVFO(.b)
        let updated = "FO 1,0435000000,1,2,1,0,1,1,08,09,002,00600000,0"
        await mock.setResponse(for: Self.cr("FO 1"), response: Self.cr(classic))
        await mock.setResponse(for: Self.cr(updated), response: Self.cr(updated))
        try await radio.setFunction(.ctcssSquelch, enabled: true)
        #expect(await mock.recordedWrites.suffix(2) == [Self.cr("FO 1"), Self.cr(updated)])
        // Character 24 of the record is the ct flag Hamlib toggles.
        #expect(Array(updated)[24] == "1" && Array(classic)[24] == "0")
    }

    @Test func thd74ToneUsesToneEnabledField() async throws {
        let mock = MockTransport()
        let radio = THD72Protocol(transport: mock, capabilities: .full, family: .thd74)
        try await radio.connect()
        await mock.reset()
        var fields = try KenwoodFOLayout.thd74.parse(modern, vfo: .a)
        fields[8] = "1"
        let updated = "FO " + fields.joined(separator: ",")
        await mock.setResponse(for: Self.cr("FO 0"), response: Self.cr(modern))
        await mock.setResponse(for: Self.cr(updated), response: Self.cr(updated))
        try await radio.setFunction(.ctcssTone, enabled: true)
        #expect(await mock.recordedWrites == [Self.cr("FO 0"), Self.cr(updated)])
    }

    @Test func thd75VOXIsEchoed() async throws {
        let mock = MockTransport()
        let radio = THD72Protocol(transport: mock, capabilities: RadioCapabilitiesDatabase.Kenwood.thd75, family: .thd74)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Self.cr("VX 1"), response: Self.cr("VX 1"))
        try await radio.setFunction(.vox, enabled: true)
        await mock.setResponse(for: Self.cr("VX"), response: Self.cr("VX 1"))
        #expect(try await radio.getFunction(.vox))
    }

    @Test func thfLockUsesLK() async throws {
        let mock = MockTransport()
        let radio = THFamilyCAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        await mock.setResponse(for: Self.cr("LK 0"), response: Self.cr("LK 0"))
        try await radio.setFunction(.lock, enabled: false)
        await mock.setResponse(for: Self.cr("LK"), response: Self.cr("LK 1"))
        #expect(try await radio.getFunction(.lock))
        await #expect(throws: RigError.self) { try await radio.setFunction(.ctcssTone, enabled: true) }
    }

    @Test func orionLockAddressesVFOA() async throws {
        let mock = MockTransport()
        let radio = TenTecOrionProtocol(transport: mock, radioModel: .orionII, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        try await radio.setFunction(.lock, enabled: true)
        try await radio.setFunction(.lock, enabled: false)
        #expect(await mock.recordedWrites == [Self.cr("*AL"), Self.cr("*AU")])
        await mock.setResponse(for: Self.cr("?AU"), response: Self.cr("@AL"))
        #expect(try await radio.getFunction(.lock))
    }

    // MARK: Yaesu CT0

    private func yaesu(_ radio: RadioDefinition, ct: String) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("CT0;".utf8), response: Data("CT0\(ct);".utf8))
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0840;".utf8))
        return (rig, mock)
    }

    /// newcat_get_func: TONE is CT0 2, TSQL CT0 1 (newcat.c:6859).
    @Test func newcatToneAndTsqlReadDistinctCodes() async throws {
        let (rig, _) = try await yaesu(.Yaesu.ft991, ct: "1")
        #expect(!(try await rig.getFunction(.ctcssTone)))
        #expect(try await rig.getFunction(.ctcssSquelch))
    }

    @Test(arguments: [
        // (current CT, function, enabled, expected write)
        ("0", RigFunction.ctcssTone, true, "CT01;"), ("2", .ctcssTone, true, nil),
        ("2", .ctcssTone, false, "CT00;"), ("1", .ctcssSquelch, true, "CT02;"),
        ("2", .ctcssSquelch, false, "CT01;"), ("0", .ctcssSquelch, false, nil),
    ] as [(String, RigFunction, Bool, String?)])
    func ftx1ToneReadModifyWrite(current: String, function: RigFunction, enabled: Bool, write: String?) async throws {
        let (rig, mock) = try await yaesu(.Yaesu.ftx1, ct: current)
        try await rig.setFunction(function, enabled: enabled)
        let sets = await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
            .filter { $0 != "CT0;" && $0 != "ID;" }
        #expect(sets == (write.map { [$0] } ?? []))
    }
}
