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
    func advertisesUpDownTune(radio: RadioDefinition) {
        #expect(radio.capabilities.supportedVFOOperations == [.stepUp, .stepDown, .tune])
    }

    @Test func eagleAdvertisesNoneUntilSetMemExists() {
        // TT599_VFO_OPS is TO_VFO | FROM_VFO, which need rig_set_mem's channel.
        #expect(RadioDefinition.TenTec.eagle.capabilities.supportedVFOOperations.isEmpty)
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

    @Test func memoryOperationsAreGatedBeforeWriting() async throws {
        let (rig, mock) = try await connect(.TenTec.orion)
        for op in [VFOOperation.memoryToVFO, .vfoToMemory, .copyVFO, .bandUp] {
            await #expect(throws: RigError.self) { try await rig.performVFOOperation(op) }
        }
        #expect(await mock.recordedWrites.isEmpty)
    }
}
