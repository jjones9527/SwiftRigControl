import Foundation
import Testing
@testable import RigControl

/// Kenwood-family Hamlib-unit levels (kenwood.c, ts2000.c, ts590.c,
/// ts890s.c, flex6xxx.c). Writes match Hamlib 49d0aeb on 16 models.
@Suite struct KenwoodHamlibLevelTests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    private func make(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        // Setters are confirmed with ID; (kenwood_transaction).
        let ids = ["TS-2000": "019", "TS-590S": "021", "TS-590SG": "023", "TS-890S": "024"]
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID\(ids[radio.model] ?? "019");"))
        return (rig, mock)
    }

    private func sets(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
    }

    @Test func ts2000VOXDelayAndMeter() async throws {
        let (rig, mock) = try await make(.Kenwood.ts2000)
        try await rig.setLevel(.voxDelay, value: 5)
        try await rig.setLevel(.meter, value: 4)   // RIG_METER_ALC
        #expect(await sets(mock) == ["VD0500;", "RM3;"])
        await mock.setResponse(for: Self.ascii("VD;"), response: Self.ascii("VD1500;"))
        #expect(try await rig.level(.voxDelay) == 15)
        await mock.setResponse(for: Self.ascii("RM;"), response: Self.ascii("RM10000;"))
        #expect(try await rig.level(.meter) == 1)   // RIG_METER_SWR
    }

    @Test func ts590UsbAFUsesItsMenuPerModel() async throws {
        let (sg, sgMock) = try await make(.Kenwood.ts590SG)
        try await sg.setLevel(.usbAF, value: 0.5)
        #expect(await sets(sgMock) == ["EX07200005;"])
        await sgMock.setResponse(for: Self.ascii("EX0720000;"), response: Self.ascii("EX07200009;"))
        #expect(try await sg.level(.usbAF) == 1.0)
        let (s, sMock) = try await make(.Kenwood.ts590S)
        try await s.setLevel(.usbAF, value: 0.5)
        #expect(await sets(sMock) == ["EX06500005;"])
    }

    @Test func ts890UsbAFIsThreeDigits() async throws {
        let (rig, mock) = try await make(.Kenwood.ts890S)
        try await rig.setLevel(.usbAF, value: 0.5)
        #expect(await sets(mock) == ["EX00708 050;"])
    }

    @Test func voxDelayOutsideHamlibRangeRejectsBeforeIO() async throws {
        let (rig, mock) = try await make(.Kenwood.ts2000)
        await #expect(throws: RigError.self) { try await rig.setLevel(.voxDelay, value: 31) }
        #expect(await sets(mock).isEmpty)
    }

    @Test func metersHamlibRefusesAreNotOffered() async throws {
        let (rig, mock) = try await make(.Kenwood.ts590SG)
        await #expect(throws: RigError.self) { try await rig.setLevel(.meter, value: 1) }
        #expect(await sets(mock).isEmpty)
    }

    /// pihpsdr_get_level reads VD/SD as /100 and RM as /10000; its
    /// set_level refuses all three (pihpsdr.c).
    @Test func piHPSDRLevelsAreReadOnly() async throws {
        let (rig, mock) = try await make(.Flex.pihpsdr)
        #expect(await rig.readableHamlibLevels.isSuperset(of: [.voxDelay, .breakInDelay, .meter]))
        #expect(await rig.writableHamlibLevels.isDisjoint(with: [.voxDelay, .breakInDelay, .meter]))
        await mock.setResponse(for: Self.ascii("VD;"), response: Self.ascii("VD1500;"))
        await mock.setResponse(for: Self.ascii("SD;"), response: Self.ascii("SD0500;"))
        await mock.setResponse(for: Self.ascii("RM;"), response: Self.ascii("RM20000;"))
        #expect(try await rig.level(.voxDelay) == 15)
        #expect(try await rig.level(.breakInDelay) == 5)
        #expect(try await rig.level(.meter) == 2)
        await #expect(throws: RigError.self) { try await rig.setLevel(.voxDelay, value: 5) }
    }
}
