import Foundation
import Testing
@testable import RigControl

/// FTX-1 `PC` carries the head: `PC1nnn` field head, `PC2nnn` SPA-1
/// (Hamlib `ftx1_audio.c:310-455`).
@Suite struct FTX1PowerTests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    private func connect(reply: String) async throws -> (MockTransport, YaesuCATProtocol) {
        let mock = MockTransport()
        let proto = try #require(RadioDefinition.Yaesu.ftx1.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await proto.connect()
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID0840;"))
        await mock.setResponse(for: Self.ascii("PC;"), response: Self.ascii(reply))
        return (mock, proto)
    }

    private func sets(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites
            .map { String(decoding: $0, as: UTF8.self) }
            .filter { $0 != "ID;" && $0 != "PC;" }
    }

    /// Sets go through the checked exchange (`AI;`, setting, `PC;`, `ID;`;
    /// Hamlib 65085e27f), so these script an in-order radio.
    private func setWire(head: String, watts: Int, wire: String) async throws -> [String] {
        let radio = FTX1Radio()
        await radio.script("PC;", [head], [wire])
        let ftx1 = try #require(RadioDefinition.Yaesu.ftx1.createProtocol(transport: radio) as? YaesuCATProtocol)
        try await ftx1.connect()
        await radio.clearWrites()
        try await ftx1.setPower(watts)
        return await radio.writes.filter { $0.hasPrefix("PC") && $0 != "PC;" }
    }

    @Test func fieldHeadSetsPC1() async throws {
        for (watts, wire) in [(5, "PC1005;"), (10, "PC1010;"), (50, "PC1010;"), (0, "PC10.5;")] {
            #expect(try await setWire(head: "PC1006;", watts: watts, wire: wire) == [wire], "\(watts) W")
        }
    }

    @Test func spa1SetsPC2() async throws {
        for (watts, wire) in [(50, "PC2050;"), (100, "PC2100;"), (2, "PC2005;")] {
            #expect(try await setWire(head: "PC2075;", watts: watts, wire: wire) == [wire], "\(watts) W")
        }
    }

    @Test(arguments: [("PC1005;", 5), ("PC10.5;", 1), ("PC2100;", 100), ("PC2050;", 50)])
    func readsTheWattsAfterTheHeadDigit(reply: String, watts: Int) async throws {
        let (_, ftx1) = try await connect(reply: reply)
        #expect(try await ftx1.getPower() == watts)
    }

    @Test func rejectsAnUnknownHead() async throws {
        let (_, ftx1) = try await connect(reply: "PC3005;")
        await #expect(throws: RigError.self) { _ = try await ftx1.getPower() }
    }

    @Test(arguments: ["PC11e100;", "PC1nan;", "PC1inf;", "PC1-01;", "PC1+01;", "PC1000;", "PC1011;", "PC2004;", "PC2101;", "PC2005junk;", "PC11;", "PC11.55;", "PC21.5;"])
    func malformedPowerRepliesThrow(reply: String) async throws {
        let (mock, ftx1) = try await connect(reply: reply)
        await #expect(throws: RigError.self) { _ = try await ftx1.getPower() }
        await #expect(throws: RigError.self) { try await ftx1.setPower(5) }
        #expect(await sets(mock).isEmpty)
    }

    @Test(arguments: [("PC10.5;", 0.05), ("PC11.5;", 0.15), ("PC1005;", 0.5), ("PC1010;", 1.0), ("PC2050;", 0.5), ("PC2100;", 1.0)])
    func rigctldReadsHeadSpecificFractions(reply: String, fraction: Double) async throws {
        let rig = try RigController(radio: .Yaesu.ftx1, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.setResponse(for: Self.ascii("PC;"), response: Self.ascii(reply))
        let response = await RigctldCommandHandler(rigController: rig).handle(.getLevel(name: "RFPOWER"))
        #expect(response.returnCode == .ok)
        #expect(response.data == [String(format: "%.6f", fraction)])
    }

    @Test(arguments: [("PC1005;", "0.5", "PC1005;"), ("PC1005;", "0.05", "PC10.5;"), ("PC1005;", "0.15", "PC11.5;"), ("PC2050;", "0.5", "PC2050;")])
    func rigctldWritesHeadSpecificFractions(reply: String, fraction: String, expected: String) async throws {
        let radio = FTX1Radio()
        await radio.script("PC;", [reply], [expected])
        let rig = try RigController(radio: .Yaesu.ftx1, transport: radio)
        try await rig.connect()
        let response = await RigctldCommandHandler(rigController: rig).handle(.setLevel(name: "RFPOWER", value: fraction))
        #expect(response.returnCode == .ok)
        #expect(await radio.writes.contains(expected))
    }

    /// Hamlib 7f22515 gave the FTX-1 its own power2mW / mW2power, scaled by
    /// the head (ftx1_audio.c:1020-1046): 10 W on a field head, 100 W on the
    /// SPA-1. Frequency doesn't matter. With no head, Hamlib a0dc55d87
    /// returns ENAVAIL (FTX1ExchangeTests.powerConversionNeedsTheHead).
    @Test(arguments: [("PC1005;", 5000, 10_000), ("PC2050;", 50_000, 100_000)])
    func rigctldPowerConversionUsesTheHeadScale(reply: String, halfMW: Int, fullMW: Int) async throws {
        let rig = try RigController(radio: .Yaesu.ftx1, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.setResponse(for: Self.ascii("PC;"), response: Self.ascii(reply))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.power2mW(power: 0.5, frequency: 432_100_000, mode: "USB")).data == ["\(halfMW)"])
        #expect(await handler.handle(.power2mW(power: 0.0555, frequency: 14_074_000, mode: "USB")).data
                == ["\(Int(0.0555 * Double(fullMW) + 0.5))"])
        #expect(await handler.handle(.mW2power(powerMW: halfMW, frequency: 14_074_000, mode: "USB")).data == ["0.500000"])
        #expect(await handler.handle(.mW2power(powerMW: fullMW * 2, frequency: 14_074_000, mode: "USB")).data == ["1.000000"])
    }

    @Test func otherNewcatRadiosKeepPlainPC() async throws {
        let mock = MockTransport()
        let proto = RadioDefinition.Yaesu.ft991A.createProtocol(transport: mock)
        try await proto.connect()
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID0670;"))
        try await (proto as! YaesuCATProtocol).setPower(50)
        #expect(await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) } == ["PC050;", "ID;"])
    }

    /// Hamlib bdd8272 `FTX1_RFPOWER_METER_CAL`: raw 95 is 20 on the SPA-1
    /// scale; `ftx1_get_level` divides a field head's reading by 10.
    @Test func rfPowerMeterScalesByHead() async throws {
        for (pc, watts, fraction) in [("PC2075;", 20.0, 0.2), ("PC1006;", 2.0, 0.2)] {
            let (mock, ftx1) = try await connect(reply: pc)
            await mock.setResponse(for: Self.ascii("RM5;"), response: Self.ascii("RM5095000;"))
            let reading = try await ftx1.getRFPowerOut()
            #expect(abs((reading.physicalValue ?? -1) - watts) < 1e-6, "\(pc)")
            #expect(abs(reading.normalized - fraction) < 1e-6, "\(pc)")
            #expect(await mock.recordedWrites.contains(Self.ascii("RM5;")))
        }
    }
}
