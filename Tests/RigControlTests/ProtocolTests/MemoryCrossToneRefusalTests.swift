import Foundation
import Testing
@testable import RigControl

/// Every `setMemoryChannel` that cannot store a cross tone refuses one with
/// `unsupportedOperation` before any I/O, rather than writing one direction.
/// (IC-7100 / IC-9700 banked writes: IcomBankedMemoryContentTests.)
@Suite struct MemoryCrossToneRefusalTests {

    private static func cross(_ hz: UInt64) -> MemoryChannel {
        MemoryChannel(number: 5, frequency: hz, mode: .fm, toneFrequency: 88.5, dcsCode: 23, crossToneMode: .toneToDCS)
    }

    private func expectRefusal(_ radio: RadioDefinition, hz: UInt64 = 29_600_000, id: String? = nil) async throws {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        if let id { await mock.setResponse(for: Data("ID;".utf8), response: Data("\(id);".utf8)) }
        do {
            try await rig.setMemoryChannel(Self.cross(hz))
            Issue.record("\(radio.fullName) accepted a cross tone")
        } catch let RigError.unsupportedOperation(message) {
            #expect(message.contains("cross tone"), "\(radio.fullName): \(message)")
        }
        let writes = await mock.recordedWrites.filter { $0 != Data("ID;".utf8) }
        #expect(writes.isEmpty, "\(radio.fullName)")
    }

    /// IC-7600 and IC-7300MK2 (`1A 00` record without DCS), IC-7300 and IC-9700
    /// (frequency and mode through the VFO).
    @Test func icom() async throws {
        try await expectRefusal(.Icom.ic7600())
        try await expectRefusal(.Icom.ic7300MK2())
        try await expectRefusal(.Icom.ic7300())
        try await expectRefusal(.Icom.ic9700(), hz: 145_500_000)
    }

    /// Kenwood HF and Yaesu newcat (native `set_channel` ports).
    @Test func nativeWriters() async throws {
        try await expectRefusal(.Kenwood.ts2000, id: "ID019")
    }

    /// The Dummy radio is an in-memory store: it keeps the cross tone whole.
    @Test func dummyKeepsTheCrossTone() async throws {
        let proto = DummyCATProtocol(transport: MockSerialTransport())
        try await proto.connect()
        try await proto.setMemoryChannel(Self.cross(145_500_000))
        #expect(try await proto.getMemoryChannel(5) == Self.cross(145_500_000))
    }
}
