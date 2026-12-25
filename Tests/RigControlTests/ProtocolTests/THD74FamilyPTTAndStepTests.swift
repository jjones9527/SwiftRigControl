import Foundation
import Testing
@testable import RigControl

/// TH-D74 / TH-D75 PTT and frequency rounding against Hamlib's `thd74.c`
/// (ba5c3640c): `thd74_set_ptt` sends `TX` / `RX` alone, and `thd74_set_freq`
/// rounds to the band's tuning step from the `FO` record. Mock-tested only.
@Suite struct THD74FamilyPTTAndStepTests {

    private func make(_ radio: RadioDefinition) async throws -> (any CATProtocol, MockSerialTransport) {
        let mock = MockSerialTransport()
        let proto = radio.protocolFactory(mock)
        try await proto.connect()
        await mock.reset()
        return (proto, mock)
    }

    private func sent(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    /// `FO 0` reply in the TH-D74 layout: band, frequency, offset, rx step,
    /// tx step, mode, fine on, fine step, then the tone and shift fields.
    private static func record(_ frequency: String, rxStep: String, fine: String, fineStep: String) -> String {
        ["FO 0", frequency, "0000600000", rxStep, "0", "0", fine, fineStep, "0", "0", "0", "0", "0", "0", "08", "08", "000", "0"]
            .joined(separator: ",")
    }

    @Test(arguments: ["TH-D74", "TH-D75"])
    func pttSendsTXAndRXWithoutABandChange(model: String) async throws {
        let (proto, mock) = try await make(model == "TH-D74" ? .Kenwood.thd74 : .Kenwood.thd75)
        await mock.setResponse(for: Data("TX\r".utf8), response: Data("TX 0\r".utf8))
        await mock.setResponse(for: Data("RX\r".utf8), response: Data("RX\r".utf8))
        try await proto.setPTT(true)
        try await proto.setPTT(false)
        #expect(await sent(mock) == ["TX\r", "RX\r"])
    }

    /// The hardware-verified TH-D72A keeps `BC 0` before `TX` (thd72_set_ptt).
    @Test func thd72AStillSelectsBandABeforeTX() async throws {
        let (proto, mock) = try await make(.Kenwood.thd72A)
        await mock.setResponse(for: Data("BC 0\r".utf8), response: Data("BC 0\r".utf8))
        await mock.setResponse(for: Data("TX\r".utf8), response: Data("TX 0\r".utf8))
        try await proto.setPTT(true)
        #expect(await sent(mock) == ["BC 0\r", "TX\r"])
    }

    /// rx step 0 = 5 kHz, 5 = 12.5 kHz, A = 50 kHz; fine step 1 = 100 Hz.
    @Test(arguments: [
        ("0", "0", "0", 145_001_000, "0145000000"),
        ("0", "0", "0", 145_002_500, "0145005000"),  // a half rounds away from zero
        ("5", "0", "0", 145_018_000, "0145012500"),
        ("A", "0", "0", 145_030_000, "0145050000"),
        ("0", "1", "1", 145_001_049, "0145001000"),
    ])
    func setFrequencyRoundsToTheTuningStep(rxStep: String, fine: String, fineStep: String,
                                           hz: Int, written: String) async throws {
        let (proto, mock) = try await make(.Kenwood.thd75)
        let current = Self.record("0145000000", rxStep: rxStep, fine: fine, fineStep: fineStep)
        let updated = Self.record(written, rxStep: rxStep, fine: fine, fineStep: fineStep)
        await mock.setResponse(for: Data("FO 0\r".utf8), response: Data((current + "\r").utf8))
        await mock.setResponse(for: Data((updated + "\r").utf8), response: Data((updated + "\r").utf8))
        try await proto.setFrequency(UInt64(hz), vfo: .a)
        #expect(await sent(mock) == ["FO 0\r", updated + "\r"])
    }

    @Test func unreadableStepLeavesTheFrequency() {
        #expect(THD72Protocol.thd74RoundedToStep(145_001_000, record: "FO 0,0145000000") == 145_001_000)
        #expect(THD72Protocol.thd74RoundedToStep(145_001_000,
            record: Self.record("0145000000", rxStep: "C", fine: "0", fineStep: "0")) == 145_001_000)
    }
}
