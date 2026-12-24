import Foundation
import Testing
@testable import RigControl

/// rigctld `power2mW` / `mW2power` per model, as Hamlib computes them at
/// 814b01163 (``HamlibPowerConversion``). Every expected value here was
/// printed by Hamlib's `rigctl` (`Scripts/hamlib-power-diff.py`).
/// Through v1.5.0 every radio but the FTX-1 and K4 used the catalog
/// wattage and ignored frequency and mode: 50% AM on an IC-7300 at
/// 7.074 MHz was 50000 mW, where Hamlib says 12500.
@Suite struct HamlibPowerConversionTests {

    private func make(_ name: String, replies: [String: String] = [:]) async throws
        -> (RigctldCommandHandler, MockSerialTransport)
    {
        let radio = try #require(RadioDefinition.allSupportedRadios.first { $0.fullName == name })
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connectAnsweringK2()
        let mock = await rig.rawProtocol.transport as! MockSerialTransport
        await mock.reset()
        for (query, reply) in replies {
            await mock.setResponse(for: Data(query.utf8), response: Data(reply.utf8))
        }
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    private func toMW(_ handler: RigctldCommandHandler, _ power: Double, _ hz: UInt64, _ mode: String) async -> String {
        wire(await handler.handle(.power2mW(power: power, frequency: hz, mode: mode)))
    }

    private func toPower(_ handler: RigctldCommandHandler, _ mw: Int, _ hz: UInt64, _ mode: String) async -> String {
        wire(await handler.handle(.mW2power(powerMW: mw, frequency: hz, mode: mode)))
    }

    /// The default-protocol reply without its newline.
    private func wire(_ response: RigctldResponse) -> String {
        response.formatDefault().trimmingCharacters(in: .newlines)
    }

    // MARK: - icom_power2mW / icom_mW2power (IC-705/905/9700/7300/7300MK2)

    @Test func icomUsesTheBandAndModeRange() async throws {
        let (handler, _) = try await make("Icom IC-7300")
        #expect(await toMW(handler, 0.5, 7_074_000, "AM") == "12500")       // the 25 W AM range
        #expect(await toMW(handler, 0.5, 7_074_000, "USB") == "50000")
        #expect(await toMW(handler, 0.333, 14_074_000, "USB") == "33300")
        // No range: icom_power2mW falls back to 100 W rather than failing.
        #expect(await toMW(handler, 0.5, 1000, "USB") == "50000")
        // icom_mW2power: a fraction of 100 W, -RIG_EINVAL above it.
        #expect(await toPower(handler, 33_333, 14_074_000, "USB") == "0.333330")
        #expect(await toPower(handler, 100_001, 14_074_000, "USB") == "RPRT -1")
        #expect(await toPower(handler, 0, 14_074_000, "USB") == "RPRT -1")
    }

    // MARK: - rig_power2mW / rig_mW2power (generic)

    @Test func genericUsesTheTXRangeAndRefusesOffBand() async throws {
        let (handler, _) = try await make("Kenwood TS-590SG")
        #expect(await toMW(handler, 0.5, 14_074_000, "USB") == "50000")
        #expect(await toMW(handler, 0.5, 7_074_000, "AM") == "12500")
        #expect(await toMW(handler, 0.5, 1000, "USB") == "RPRT -1")
        // PKTUSB has no TS-590SG TX range; USB-D parses to PKTUSB.
        #expect(await toMW(handler, 0.5, 14_074_000, "PKTUSB") == "RPRT -1")
        #expect(await toMW(handler, 0.5, 14_074_000, "USB-D") == "RPRT -1")
        #expect(await toPower(handler, 12_500, 7_074_000, "AM") == "0.500000")
        // Above the range: clamped, and RIG_ETRUNC comes back *positive*.
        let over = await handler.handle(.mW2power(powerMW: 200_000, frequency: 14_074_000, mode: "USB"))
        #expect(over.returnCode == .argTruncated)
        #expect(over.formatDefault() == "RPRT 10\n")
        #expect(await toPower(handler, -5, 14_074_000, "USB") == "RPRT 10")   // %u wraps
        #expect(await toPower(handler, 0, 14_074_000, "USB") == "RPRT -1")
    }

    /// With RX range list #1 empty, rig_init copies RX list #2 into the
    /// state's TX list (src/rig.c:1228-1236), so the generic routines see
    /// a high power of -1 W.
    @Test func emptyRXListOneUsesRXListTwo() async throws {
        let (handler, _) = try await make("Icom IC-706")
        #expect(await toMW(handler, 1, 14_074_000, "USB") == "-1")
        #expect(await toMW(handler, 0.5, 14_074_000, "USB") == "0")
        #expect(await toMW(handler, 0.5, 1000, "USB") == "RPRT -1")
        #expect(await toPower(handler, 5000, 14_074_000, "USB") == "RPRT 10")
    }

    // MARK: - newcat_power2mW / newcat_mW2power

    @Test(arguments: [("Yaesu FTDX-5000", "ID0362", "100000"), ("Yaesu FT-991", "ID0570", "50000"),
                      ("Yaesu FTDX-9000", "ID0103", "200000"),
                      // newcat's switch has no FTDX-101MP case: 100 W.
                      ("Yaesu FTDX-101MP", "ID0682", "50000")])
    func newcatScalesByTheRadiosID(name: String, id: String, half: String) async throws {
        let (handler, _) = try await make(name, replies: ["ID;": "\(id);"])
        #expect(await toMW(handler, 0.5, 14_074_000, "USB") == half, "\(name)")
    }

    @Test func newcatMW2powerIsNotClamped() async throws {
        let (handler, _) = try await make("Yaesu FT-991", replies: ["ID;": "ID0570;"])
        #expect(await toPower(handler, 300_000, 14_074_000, "USB") == "3.000000")
        let (fiveK, _) = try await make("Yaesu FTDX-5000", replies: ["ID;": "ID0362;"])
        #expect(await toPower(fiveK, 300_000, 14_074_000, "USB") == "1.500000")
    }

    // MARK: - k3_power2mW (with the generic rig_mW2power)

    @Test func k3ScalesByItsMaximum() async throws {
        let (k3, _) = try await make("Elecraft K3", replies: ["OM;": "OM AP----------;"])
        #expect(await toMW(k3, 0.5, 14_074_000, "USB") == "55000")
        let (kx3, _) = try await make("Elecraft KX3", replies: ["OM;": "OM A-----------;", "BN;": "BN09;"])
        #expect(await toMW(kx3, 0.5, 14_074_000, "USB") == "6000")
    }

    // MARK: - ft817_power2mW / ft817_mW2power

    @Test func ft817IsSixWatts() async throws {
        let (handler, _) = try await make("Yaesu FT-817")
        #expect(await toMW(handler, 0.333, 14_074_000, "USB") == "1998")
        #expect(await toPower(handler, 12_000, 14_074_000, "USB") == "2.000000")
    }

    // MARK: - k4_mW2power

    @Test func k4AboveItsMaximumIsPositiveETRUNC() async throws {
        let (handler, mock) = try await make("Elecraft K4")
        await mock.setResponse(for: Data("OM;".utf8), response: Data("OMAP----------4;".utf8))
        #expect(await toPower(handler, 110_001, 14_074_000, "USB") == "RPRT 10")
        #expect(await toPower(handler, 55_000, 14_074_000, "USB") == "0.500000")
    }

    // MARK: - Table

    @Test func everyCatalogRadioWithAHamlibModelHasAnEntry() {
        for radio in RadioDefinition.allSupportedRadios where !radio.fullName.hasPrefix("FlexRadio SmartSDR") {
            #expect(HamlibPowerConversion.models[radio.fullName] != nil, "\(radio.fullName)")
        }
        let ic7300 = HamlibPowerConversion.models["Icom IC-7300"]
        #expect(ic7300?.backend == .icom)
        #expect(ic7300?.hamlib == 3073)
        #expect(HamlibPowerConversion.models["Yaesu FTX-1"]?.backend == .ftx1)
        #expect(HamlibPowerConversion.modeMask("CW-R") == HamlibPowerConversion.modeMask("CWR"))
        #expect(HamlibPowerConversion.modeMask("usb") == 0)   // rig_parse_mode is case-sensitive
    }

    @Test func extendedReplyCarriesThePositiveCode() {
        let response = RigctldResponse(positiveTruncationFor: .mW2power(powerMW: 200_000, frequency: 14_074_000, mode: "USB"))
        #expect(response.formatExtended().hasSuffix("RPRT 10\n"))
    }
}
