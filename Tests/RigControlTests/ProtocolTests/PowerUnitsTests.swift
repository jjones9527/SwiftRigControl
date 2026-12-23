import Foundation
import Testing
@testable import RigControl

/// RF power units, end to end.
///
/// CI-V `14 0A` is a 0–255 fraction of rated output on every Icom and
/// Xiegu: Hamlib sends `fraction × 255` whatever the wattage
/// (`icom.c:3558`). Kenwood, Yaesu newcat and Elecraft `PC` is watts
/// (`kenwood.c:3459`, `ftdx101mp.c:121`, `k3.c:2023`).
///
/// Through v1.3.1 rigctld `L RFPOWER` always converted to watts and the
/// catalog said `.percentage` for nearly every radio, so on a 200 W
/// IC-7851 `L RFPOWER 0.5` keyed full power, on a 10 W IC-705 `1.0` gave
/// 10%, and the 200 W Kenwood / Yaesu radios got a percentage in `PC`.
/// The CI-V frames below were checked against Hamlib `91e7b97` with
/// `Scripts/hamlib-set-matrix.py`.
///
/// Since the 2026-12-22 digest, `L RFPOWER` on CI-V goes through the
/// Hamlib-unit level path and sends Hamlib's nearest code
/// (`icom_level_code`, icom.c:3405-3418 and 3781 at 814b01163): 0.5 is
/// `01 28`. Since v1.6.0 the whole-percent ``RigController/setPower(_:)``
/// path sends the same nearest code (50% = `01 28`, was `01 27`). `l RFPOWER` prints `(float) code / 255`
/// (icom.c:4942).
@Suite struct PowerUnitsTests {

    private static func ack(_ address: UInt8) -> Data {
        Data([0xFE, 0xFE, 0xE0, address, 0xFB, 0xFD])
    }

    private static func powerFrame(_ address: UInt8, _ bcd: [UInt8]) -> Data {
        Data([0xFE, 0xFE, address, 0xE0, 0x14, 0x0A] + bcd + [0xFD])
    }

    private func makeIcom(_ radio: RadioDefinition, address: UInt8) async throws
        -> (RigController, RigctldCommandHandler, MockSerialTransport)
    {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = await rig.rawProtocol.transport as! MockSerialTransport
        await mock.reset()
        return (rig, RigctldCommandHandler(rigController: rig), mock)
    }

    // MARK: - Catalog

    /// Every catalog radio's `powerUnits` matches what its protocol's
    /// `setPower` takes.
    @Test func catalogPowerUnitsFollowTheProtocol() {
        let transport = MockSerialTransport()
        for radio in RadioDefinition.allSupportedRadios {
            let caps = radio.capabilities
            if radio.createProtocol(transport: transport) is IcomCIVProtocol {
                #expect(caps.powerUnits == .percentage, "\(radio.fullName)")
            } else {
                #expect(caps.powerUnits == .watts(max: caps.maxPower), "\(radio.fullName)")
            }
        }
    }

    @Test func capabilitiesDefaultToWatts() {
        #expect(RigCapabilities(maxPower: 15).powerUnits == .watts(max: 15))
        #expect(RigCapabilities(maxPower: 10, powerUnits: .percentage).powerUnits == .percentage)
    }

    // MARK: - rigctld RFPOWER on CI-V radios

    @Test(arguments: [
        ("IC-705 (10 W)", RadioDefinition.Icom.ic705(), UInt8(0xA4)),
        ("IC-7851 (200 W)", RadioDefinition.Icom.ic7851(), UInt8(0x8E)),
        ("IC-7600 (100 W)", RadioDefinition.Icom.ic7600(), UInt8(0x7A)),
        ("G90 (20 W)", RadioDefinition.Xiegu.g90, UInt8(0x88)),
    ])
    func rigctldRFPowerSendsAFractionOf255(name: String, radio: RadioDefinition, address: UInt8) async throws {
        let cases: [(String, [UInt8])] = [
            ("0.5", [0x01, 0x28]), ("1", [0x02, 0x55]), ("0.05", [0x00, 0x13]),
            // No 0.05 floor: icom_set_level sends the code as is (icom.c:3781).
            ("0", [0x00, 0x00]), ("0.02", [0x00, 0x05]),
        ]
        for (value, bcd) in cases {
            let (_, handler, mock) = try await makeIcom(radio, address: address)
            let frame = Self.powerFrame(address, bcd)
            await mock.setResponse(for: frame, response: Self.ack(address))
            let response = await handler.handle(.setLevel(name: "RFPOWER", value: value))
            #expect(response.returnCode == .ok, "\(name) \(value)")
            #expect(await mock.recordedWrites.contains(frame), "\(name) L RFPOWER \(value)")
        }
    }

    /// What Hamlib's rigctl prints for each code: `(float) code / 255`
    /// with `%f`. Codes 80, 131 and 182 are where a `Double` division
    /// would print one unit higher in the last place. Through the
    /// 2026-12-22 digest the bridge went through whole percent (127 read
    /// as 0.490000) and floored at 0.05 (code 0 read as 0.050000).
    @Test(arguments: [
        ([UInt8(0x01), 0x27], "0.498039"), ([0x01, 0x28], "0.501961"), ([0x00, 0x80], "0.313726"),
        ([0x01, 0x31], "0.513726"), ([0x01, 0x82], "0.713726"), ([0x02, 0x55], "1.000000"),
        ([0x00, 0x00], "0.000000"), ([0x00, 0x05], "0.019608"),
    ])
    func rigctldRFPowerReadsWhatHamlibPrints(bcd: [UInt8], printed: String) async throws {
        let (_, handler, mock) = try await makeIcom(.Icom.ic705(), address: 0xA4)
        await mock.setResponse(
            for: Data([0xFE, 0xFE, 0xA4, 0xE0, 0x14, 0x0A, 0xFD]),
            response: Self.powerFrame(0xA4, bcd).replacingAddresses(radio: 0xA4)
        )
        let response = await handler.handle(.getLevel(name: "RFPOWER"))
        #expect(response.data == [printed])
    }

    /// Xiegu: the X6100 reads like any Icom; the G90 answers `02 5F`
    /// (265) at full power and g90_get_level clamps it to 1.0
    /// (xiegu.c:1548-1556 at 814b01163).
    @Test func rigctldRFPowerOnXiegu() async throws {
        let (_, x6100, x6100Mock) = try await makeIcom(.Xiegu.x6100, address: 0xA4)
        await x6100Mock.setResponse(
            for: Data([0xFE, 0xFE, 0xA4, 0xE0, 0x14, 0x0A, 0xFD]),
            response: Self.powerFrame(0xA4, [0x01, 0x28]).replacingAddresses(radio: 0xA4)
        )
        #expect(await x6100.handle(.getLevel(name: "RFPOWER")).data == ["0.501961"])
        let x6100Set = Self.powerFrame(0xA4, [0x01, 0x28])
        await x6100Mock.setResponse(for: x6100Set, response: Self.ack(0xA4))
        #expect(await x6100.handle(.setLevel(name: "RFPOWER", value: "0.5")).returnCode == .ok)
        #expect(await x6100Mock.recordedWrites.contains(x6100Set))

        let (_, g90, g90Mock) = try await makeIcom(.Xiegu.g90, address: 0x88)
        await g90Mock.setResponse(
            for: Data([0xFE, 0xFE, 0x88, 0xE0, 0x14, 0x0A, 0xFD]),
            response: Self.powerFrame(0x88, [0x02, 0x65]).replacingAddresses(radio: 0x88)
        )
        #expect(await g90.handle(.getLevel(name: "RFPOWER")).data == ["1.000000"])
    }

    // MARK: - No 0.05 floor on watts radios

    /// Through the 2026-12-22 digest the bridge raised `L RFPOWER` below
    /// 0.05 to 0.05 and reported a reading below 0.05 as 0.05. No Hamlib
    /// backend raises it. The TS-570D's set path writes `PC` without a
    /// check (ts570.c:379-383), so the value goes through; models whose
    /// Hamlib path refuses under a minimum are in RFPowerHamlibLimitTests.
    /// The reading is what the radio says.
    @Test func rigctldRFPowerHasNoFloorOnWattsRadios() async throws {
        let rig = try RigController(radio: .Kenwood.ts570D, connection: .mock)
        try await rig.connect()
        let mock = await rig.rawProtocol.transport as! MockSerialTransport
        let handler = RigctldCommandHandler(rigController: rig)
        for (value, wire) in [("0", "PC000;"), ("0.02", "PC002;"), ("0.5", "PC050;")] {
            await mock.reset()
            // KenwoodProtocol confirms each set with an `ID;` round trip.
            await mock.setResponse(for: Data("ID;".utf8), response: Data("ID018;".utf8))
            let response = await handler.handle(.setLevel(name: "RFPOWER", value: value))
            #expect(response.returnCode == .ok, "L RFPOWER \(value)")
            #expect(await mock.recordedWrites.contains(Data(wire.utf8)), "L RFPOWER \(value)")
        }
        for (reply, printed) in [("PC000;", "0.000000"), ("PC002;", "0.020000"), ("PC100;", "1.000000")] {
            await mock.reset()
            await mock.setResponse(for: Data("PC;".utf8), response: Data(reply.utf8))
            #expect(await handler.handle(.getLevel(name: "RFPOWER")).data == [printed], "\(reply)")
        }
    }

    // MARK: - RigController.setPower range

    @Test func percentageRadiosAcceptZeroToHundred() async throws {
        let (rig, _, mock) = try await makeIcom(.Icom.ic705(), address: 0xA4)
        let frame = Self.powerFrame(0xA4, [0x01, 0x28])
        await mock.setResponse(for: frame, response: Self.ack(0xA4))
        try await rig.setPower(50)   // threw "between 0 and 10" through v1.3.1
        #expect(await mock.recordedWrites.contains(frame))
        await #expect(throws: RigError.self) { try await rig.setPower(101) }
    }

    // MARK: - Watts on the wire

    @Test func yaesuNewcatPCIsWatts() async throws {
        let mock = MockTransport()
        let proto = try #require(
            RadioDefinition.Yaesu.ftdx101MP.createProtocol(transport: mock) as? YaesuCATProtocol
        )
        try await proto.connect()
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0682;".utf8))
        try await proto.setPower(150)
        #expect(await mock.recordedWrites.first == Data("PC150;".utf8))

        await mock.reset()
        await mock.setResponse(for: Data("PC;".utf8), response: Data("PC150;".utf8))
        #expect(try await proto.getPower() == 150)
    }

    @Test func kenwoodPCIsWatts() async throws {
        let mock = MockTransport()
        let proto = try #require(
            RadioDefinition.Lab599.tx500.createProtocol(transport: mock) as? KenwoodProtocol
        )
        try await proto.connect()
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID019;".utf8))
        try await proto.setPower(5)
        #expect(await mock.recordedWrites.first == Data("PC005;".utf8))   // was PC050

        await mock.reset()
        await mock.setResponse(for: Data("PC;".utf8), response: Data("PC010;".utf8))
        #expect(try await proto.getPower() == 10)
    }
}

private extension Data {
    /// Turns a frame addressed to the radio into the radio's reply.
    func replacingAddresses(radio: UInt8) -> Data {
        var bytes = [UInt8](self)
        bytes[2] = 0xE0
        bytes[3] = radio
        return Data(bytes)
    }
}
