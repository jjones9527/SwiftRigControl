import Foundation
import Testing
@testable import RigControl

/// Hamlib `vfo_ops` masks for the Kenwood-text backends and the Elecraft
/// TUNE switch codes (`kenwood.c:6385`, `k3.c:3169`, `k2.c:812`).
@Suite struct VFOOperationHamlibParityTests {

    @Test func kenwoodAdvertisedOpsMatchHamlibMasks() {
        let db = RadioCapabilitiesDatabase.self
        let full: Set<VFOOperation> = [.stepUp, .stepDown, .bandUp, .bandDown, .copyVFO, .tune]
        // TS2000_VFO_OPS, TS480_VFO_OPS, TS890_VFO_OPS.
        #expect(db.Kenwood.ts2000.supportedVFOOperations == full)
        #expect(db.Kenwood.ts480SAT.supportedVFOOperations == full)
        #expect(db.Kenwood.ts480HX.supportedVFOOperations == full)
        #expect(db.Kenwood.ts890S.supportedVFOOperations == full)
        // TS590_VFO_OPS: no band up/down.
        let ts590: Set<VFOOperation> = [.stepUp, .stepDown, .copyVFO, .tune]
        #expect(db.Kenwood.ts590S.supportedVFOOperations == ts590)
        #expect(db.Kenwood.ts590SG.supportedVFOOperations == ts590)
        // TS990S_VFO_OP.
        #expect(db.Kenwood.ts990S.supportedVFOOperations == [.bandUp, .bandDown, .tune])
    }

    @Test func elecraftAdvertisesUpDownTuneOnly() {
        let db = RadioCapabilitiesDatabase.Elecraft.self
        for caps in [db.k2, db.k3, db.k3S, db.k4, db.kx2, db.kx3] {
            #expect(caps.supportedVFOOperations == [.stepUp, .stepDown, .tune])
        }
    }

    private func tuneCommand(_ radio: RadioDefinition) async throws -> [String] {
        let mock = MockTransport()
        let proto = try #require(radio.createProtocol(transport: mock) as? ElecraftProtocol)
        try await proto.connectAnsweringK2()
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID017;".utf8))
        try await proto.performVFOOperation(.tune)
        return await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    @Test func elecraftTuneUsesTheModelSwitchCode() async throws {
        // K2 SW20 (KIO2 rev E Table 3; Hamlib k2.c:816 sends SWH20, which the
        // K2 ignores: found on hardware 2026-12-09), k3.c:3169 SWT19 (K3/K3S), SWT20 (KX2), SWT44 (KX3), SW40 (K4).
        #expect(try await tuneCommand(.Elecraft.k2).first == "SW20;")
        #expect(try await tuneCommand(.Elecraft.k3).first == "SWT19;")
        #expect(try await tuneCommand(.Elecraft.k3S).first == "SWT19;")
        #expect(try await tuneCommand(.Elecraft.kx2).first == "SWT20;")
        #expect(try await tuneCommand(.Elecraft.kx3).first == "SWT44;")
        #expect(try await tuneCommand(.Elecraft.k4).first == "SW40;")
    }

    @Test func elecraftRejectsOpsHamlibDoesNotAdvertise() async throws {
        let mock = MockTransport()
        let k3 = try #require(RadioDefinition.Elecraft.k3.createProtocol(transport: mock) as? ElecraftProtocol)
        try await k3.connectAnsweringK2()
        await mock.reset()
        for op in [VFOOperation.bandUp, .bandDown, .memoryToVFO, .copyVFO] {
            await #expect(throws: RigError.self) { try await k3.performVFOOperation(op) }
        }
        #expect(await mock.recordedWrites.isEmpty)
    }
}
