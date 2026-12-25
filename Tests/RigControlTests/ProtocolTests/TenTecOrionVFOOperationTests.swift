import Foundation
import Testing
@testable import RigControl

/// Hamlib `tt565_vfo_op` (orion.c:1953): "*AS+1", "*AS-1" and "*TTT".
@Suite struct TenTecOrionVFOOperationTests {

    private func connect(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (rig, mock)
    }

    private func ascii(_ s: String) -> Data { Data((s + "\r").utf8) }

    @Test(arguments: [RadioDefinition.TenTec.orion, .TenTec.orionII])
    func advertisesTT565Ops(radio: RadioDefinition) {
        // TT565_VFO_OPS: UP | DOWN | TO_VFO | FROM_VFO | TUNE (orion.h:148).
        #expect(radio.capabilities.supportedVFOOperations == [.stepUp, .stepDown, .tune, .memoryToVFO, .vfoToMemory])
    }

    @Test func eagleAdvertisesOnlyTheMemoryOps() {
        // TT599_VFO_OPS is TO_VFO | FROM_VFO (orion.h:412).
        #expect(RadioDefinition.TenTec.eagle.capabilities.supportedVFOOperations == [.memoryToVFO, .vfoToMemory])
    }

    @Test(arguments: [RadioDefinition.TenTec.orion, .TenTec.orionII, .TenTec.eagle])
    func memorySelectionIsLocalState(radio: RadioDefinition) async throws {
        let (rig, mock) = try await connect(radio)
        #expect(try await rig.selectedMemoryChannel() == 0)  // orion.c:261
        try await rig.selectMemoryChannel(42)
        #expect(try await rig.selectedMemoryChannel() == 42)
        await #expect(throws: RigError.self) { try await rig.selectMemoryChannel(-1) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func memoryTransfersCarryTheStoredChannel() async throws {
        let (rig, mock) = try await connect(.TenTec.orion)
        try await rig.selectMemoryChannel(7)
        try await rig.performVFOOperation(.memoryToVFO)
        try await rig.selectVFO(.b)
        try await rig.performVFOOperation(.vfoToMemory)
        #expect(await mock.recordedWrites == [ascii("*KRA7"), ascii("*KWB7")])
    }

    @Test func stepsAndTunesWithTheDocumentedFrames() async throws {
        let (rig, mock) = try await connect(.TenTec.orion)
        try await rig.performVFOOperation(.stepUp)
        try await rig.performVFOOperation(.stepDown)
        try await rig.performVFOOperation(.tune)
        #expect(await mock.recordedWrites == [ascii("*AS+1"), ascii("*AS-1"), ascii("*TTT")])
    }

    @Test func stepsFollowTheSelectedVFO() async throws {
        let (rig, mock) = try await connect(.TenTec.orionII)
        try await rig.selectVFO(.b)
        try await rig.performVFOOperation(.stepUp)
        try await rig.selectVFO(.a)
        try await rig.performVFOOperation(.stepDown)
        #expect(await mock.recordedWrites == [ascii("*BS+1"), ascii("*AS-1")])
    }

    @Test(arguments: [RadioDefinition.TenTec.orion, .TenTec.orionII, .TenTec.eagle])
    func mainAndSubSelectTheReceiver(radio: RadioDefinition) async throws {
        // tt565_set_vfo (orion.c:573-596, ba5c3640c): Main/Sub send "*KM" /
        // "*KS"; A/B only set vfo_curr, which Main/Sub leave alone.
        let (rig, mock) = try await connect(radio)
        try await rig.selectVFO(.b)
        try await rig.selectVFO(.sub)
        try await rig.selectVFO(.main)
        try await rig.selectVFO(.a)
        #expect(await mock.recordedWrites == [ascii("*KS"), ascii("*KM")])
    }

    @Test func receiverSelectKeepsTheRememberedVFO() async throws {
        let (rig, mock) = try await connect(.TenTec.orion)
        try await rig.selectVFO(.b)
        try await rig.selectVFO(.main)
        try await rig.performVFOOperation(.stepUp)
        #expect(await mock.recordedWrites == [ascii("*KM"), ascii("*BS+1")])
    }

    @Test func memoryOperationsAreGatedBeforeWriting() async throws {
        let (rig, mock) = try await connect(.TenTec.orion)
        for op in [VFOOperation.copyVFO, .bandUp, .memoryClear] {
            await #expect(throws: RigError.self) { try await rig.performVFOOperation(op) }
        }
        #expect(await mock.recordedWrites.isEmpty)
    }
}
