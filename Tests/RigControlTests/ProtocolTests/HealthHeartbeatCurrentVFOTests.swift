import Foundation
import Testing
@testable import RigControl

/// The health heartbeat probes the VFO the radio is already on, as a
/// rigctld request with no VFO token does (Hamlib `RIG_VFO_CURR`). With an
/// explicit VFO A, every heartbeat on an Icom sitting on VFO B was
/// `07 00`, `03`, `07 01`.
@Suite struct HealthHeartbeatCurrentVFOTests {

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }

    @Test func heartbeatOnVFOBSendsOnlyTheRead() async throws {
        let rig = try RigController(radio: .Icom.ic7100(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        let address = await proto.civAddress
        try await rig.selectVFO(.b)
        await mock.reset()
        await mock.setResponse(
            for: frame(address, [0x03]),
            response: reply(address, [0x03, 0x00, 0x40, 0x07, 0x14, 0x00]))

        await rig.startHealthMonitor(.init(heartbeatInterval: 0.05))
        // Wait for a probe rather than a fixed time: a loaded CI runner
        // can take seconds to schedule the first heartbeat.
        let deadline = ContinuousClock.now + .seconds(20)
        while await mock.recordedWrites.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        await rig.stopHealthMonitor()

        let writes = await mock.recordedWrites
        #expect(!writes.isEmpty)
        #expect(writes.allSatisfy { $0 == frame(address, [0x03]) })
    }
}
