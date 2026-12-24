import Foundation
import Testing
@testable import RigControl

@Suite struct FamilyDCDTests {
    @Test(arguments: [KenwoodDCDProfile.single, .mainOfTwo, .dualReceiver])
    func kenwoodLayoutsAndReceiverSelection(profile: KenwoodDCDProfile) async throws {
        let mock = MockTransport()
        let radio = KenwoodProtocol(transport: mock, capabilities: .full, dcdProfile: profile)
        try await radio.connectAnsweringK2()
        let query = Data("BY;".utf8)
        await mock.setResponse(for: query, response: Data((profile == .single ? "BY1;" : "BY10;").utf8))
        #expect(try await radio.getDCD(vfo: .a))
        let before = await mock.recordedWrites.count
        if profile == .dualReceiver {
            #expect(try await radio.getDCD(vfo: .sub) == false)
        } else {
            await #expect(throws: RigError.self) { _ = try await radio.getDCD(vfo: .b) }
            #expect(await mock.recordedWrites.count == before)
        }
    }

    @Test(arguments: ["BY2;", "BY10;", "BX1;", "BY1x;", "?;"])
    func kenwoodRejectsWrongLayouts(reply: String) async throws {
        let mock = MockTransport()
        let radio = KenwoodProtocol(transport: mock, capabilities: .full, dcdProfile: .single)
        try await radio.connectAnsweringK2()
        await mock.setResponse(for: Data("BY;".utf8), response: Data(reply.utf8))
        await #expect(throws: RigError.self) { _ = try await radio.getDCD(vfo: .a) }
    }

    @Test(arguments: [false, true])
    func elecraftReadsBusyFlag(active: Bool) async throws {
        let mock = MockTransport()
        // The KX family keeps BY; the K3/K3S read IC (ElecraftHamlibDigest20261222Tests).
        let radio = ElecraftProtocol(transport: mock, capabilities: .full, family: .kx)
        try await radio.connectAnsweringK2()
        await mock.setResponse(for: Data("BY;".utf8), response: Data("BY\(active ? 1 : 0);".utf8))
        #expect(try await radio.getDCD(vfo: .a) == active)
    }

    @Test(arguments: [UInt8(0), 1, 2])
    func icomValidatesSingleBooleanPayload(flag: UInt8) async throws {
        let mock = MockTransport()
        let radio = IcomCIVProtocol(transport: mock, civAddress: 0x94, radioModel: .ic7300,
            commandSet: StandardIcomCommandSet.ic7300, capabilities: RadioCapabilitiesDatabase.Icom.ic7300)
        try await radio.connectAnsweringK2()
        await mock.setResponse(for: Data([0xFE, 0xFE, 0x94, 0xE0, 0x15, 1, 0xFD]),
            response: Data([0xFE, 0xFE, 0xE0, 0x94, 0x15, 1, flag, 0xFD]))
        if flag < 2 { #expect(try await radio.getDCD(vfo: .a) == (flag == 1)) }
        else { await #expect(throws: RigError.self) { _ = try await radio.getDCD(vfo: .a) } }
    }

    @Test(arguments: [UInt8(0), 0x40, 0x80, 0xC0])
    func portableCarrierBitIsIndependentOfToneBit(status: UInt8) async throws {
        let mock = MockTransport()
        let radio = YaesuPortableCAT(transport: mock, capabilities: .full)
        try await radio.connectAnsweringK2()
        await mock.setResponse(for: Data([0, 0, 0, 0, 0xE7]), response: Data([status]))
        #expect(try await radio.getDCD(vfo: .a) == (status & 0x80 == 0))
    }

    @Test func ft847UnidirectionalDoesNotAdvertiseOrWriteDCD() async throws {
        let mock = MockTransport()
        let radio = YaesuFT847CAT(transport: mock, capabilities: .full, isUnidirectional: true)
        try await radio.connectAnsweringK2()
        let before = await mock.recordedWrites.count
        #expect(await radio.supportsDCD == false)
        await #expect(throws: RigError.self) { _ = try await radio.getDCD(vfo: .a) }
        #expect(await mock.recordedWrites.count == before)
    }

    @Test(arguments: [VFO.a, .b], [false, true])
    func thAndTmExplicitBandReplies(vfo: VFO, mobile: Bool) async throws {
        let mock = MockTransport()
        let band = vfo == .b ? "1" : "0"
        let radio: any SupportsDCD = mobile
            ? TMFamilyCAT(transport: mock, capabilities: .full)
            : THFamilyCAT(transport: mock, capabilities: .full)
        try await radio.connectAnsweringK2()
        let query = Data("BY \(band)\r".utf8)
        await mock.setResponse(for: query, response: Data("BY \(band),1\r".utf8))
        #expect(try await radio.getDCD(vfo: vfo))
        await mock.setResponse(for: query, response: Data("BY \(vfo == .b ? 0 : 1),1\r".utf8))
        await #expect(throws: RigError.self) { _ = try await radio.getDCD(vfo: vfo) }
    }
}
