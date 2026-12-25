import Foundation
import Testing
@testable import RigControl

/// Hamlib `fc2ef3320` / `b309474fe` / `a2b6bd90b`: a 0..1 level goes out as
/// the nearest code (`icom_level_code`, `icom.c:3405-3418` at 814b01163),
/// and a value whose nearest code is off 0 ... 255 is refused before any
/// frame is sent. The bridge refuses such a value on every vendor.
@Suite struct HamlibLevelCodeTests {

    // MARK: - Conversion

    @Test func nearestCode() {
        #expect(HamlibLevelCode.code(for: 0.5) == 128)
        #expect(HamlibLevelCode.code(for: 0) == 0)
        #expect(HamlibLevelCode.code(for: 1) == 255)
        // rigctl prints code 3 as 0.0117647; truncation sent code 2.
        #expect(HamlibLevelCode.code(for: 0.0117647) == 3)
        // Ten steps of 0.1f add up to 1.00000012, still code 255.
        #expect(HamlibLevelCode.code(for: 1.000_000_12) == 255)
        // IC-R75 NR is out of 240 (icom.c:3425-3428).
        #expect(HamlibLevelCode.code(for: 0.5, scale: 240) == 120)
    }

    @Test func refusesValuesOffTheCodes() {
        #expect(HamlibLevelCode.code(for: 1.003) == nil)
        #expect(HamlibLevelCode.code(for: -0.003) == nil)
        #expect(HamlibLevelCode.code(for: 50) == nil)
        #expect(HamlibLevelCode.code(for: .nan) == nil)
        #expect(HamlibLevelCode.code(for: .infinity) == nil)
    }

    @Test func everyCodeSurvivesARoundTripThroughItsPrintedValue() {
        for code in 0...255 {
            let value = Double(code) / 255
            // rigctl prints %g; our bridge prints %.6f. Both must come back.
            for text in [String(format: "%g", value), String(format: "%.6f", value)] {
                #expect(HamlibLevelCode.code(for: Double(text)!) == code, "\(text)")
            }
        }
    }

    // MARK: - Icom protocol

    private func icom(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connectAnsweringK2()
        let proto = await rig.rawProtocol as! IcomCIVProtocol
        let mock = await proto.transport as! MockSerialTransport
        await mock.reset()
        return (rig, mock, await proto.civAddress)
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func ack(_ address: UInt8) -> Data { Data([0xFE, 0xFE, 0xE0, address, 0xFB, 0xFD]) }

    @Test func icomLevelSendsThePrintedValuesCode() async throws {
        let (rig, mock, address) = try await icom(.Icom.ic7300())
        let wire = frame(address, [0x14, 0x07, 0x00, 0x03])
        await mock.setResponse(for: wire, response: ack(address))
        try await rig.setLevel(.pbtInner, value: 0.0117647)
        #expect(await mock.recordedWrites == [wire])
    }

    @Test func icomLevelOffTheCodesIsRefusedBeforeWriting() async throws {
        let (rig, mock, _) = try await icom(.Icom.ic7300())
        for value in [1.003, -0.003, 50] {
            await #expect(throws: RigError.self) { try await rig.setLevel(.pbtInner, value: value) }
            await #expect(throws: RigError.self) { try await rig.setParameter(.backlight, value: value) }
        }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func ic746ProBacklightIsTheNearestCode() async throws {
        // ic746.c:810-822 at 814b01163: two bytes from the start of the data.
        let (rig, mock, address) = try await icom(.Icom.ic746PRO())
        let wire = frame(address, [0x1A, 0x05, 0x02, 0x00, 0x03])
        await mock.setResponse(for: wire, response: ack(address))
        try await rig.setParameter(.backlight, value: 0.0117647)
        #expect(await mock.recordedWrites == [wire])
    }

    // MARK: - rigctld bridge

    private func session(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connectAnsweringK2()
        let mock = await rig.rawProtocol.transport as! MockSerialTransport
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    @Test(arguments: [
        RadioDefinition.Icom.ic7600(), .Kenwood.ts590SG, .Yaesu.ft991A, .Elecraft.k3,
    ])
    func bridgeRefusesAPercentageForAFractionOnEveryVendor(radio: RadioDefinition) async throws {
        let (handler, mock) = try await session(radio)
        for (name, value) in [("RFPOWER", "50"), ("RFPOWER", "1.003"), ("AF", "-0.003"),
                              ("RF", "2"), ("SQL", "1e300"), ("NR", "1.5"), ("NB", "40"), ("MICGAIN", "100")] {
            let response = await handler.handle(.setLevel(name: name, value: value))
            // Hamlib's K3 caps do not declare NB: rigctld answers -11 before
            // the value is read (rigctl_parse.c:4398-4407 at ba5c3640c).
            let refused: RigctldProtocol.ReturnCode = radio.model == "K3" && name == "NB" ? .notSupported : .invalidParam
            #expect(response.returnCode == refused, "L \(name) \(value) on \(radio.model)")
        }
        #expect(await mock.recordedWrites.isEmpty, "\(radio.model)")
    }

    @Test func bridgeSendsTheNearestIcomCode() async throws {
        let (handler, mock) = try await session(.Icom.ic7600())
        let address = IcomRadioModel.ic7600.defaultCIVAddress
        let wire = frame(address, [0x14, 0x01, 0x01, 0x28])
        await mock.setResponse(for: wire, response: ack(address))
        #expect(await handler.handle(.setLevel(name: "AF", value: "0.5")).returnCode == .ok)
        #expect(await mock.recordedWrites == [wire])
    }

    @Test func bridgeAcceptsTheEdgesOfTheWindow() async throws {
        let (handler, mock) = try await session(.Icom.ic7600())
        let address = IcomRadioModel.ic7600.defaultCIVAddress
        let full = frame(address, [0x14, 0x01, 0x02, 0x55])
        await mock.setResponse(for: full, response: ack(address))
        // 1.0019 × 255 = 255.48: nearest code 255, sent as full scale.
        #expect(await handler.handle(.setLevel(name: "AF", value: "1.0019")).returnCode == .ok)
        #expect(await mock.recordedWrites == [full])
    }
}
