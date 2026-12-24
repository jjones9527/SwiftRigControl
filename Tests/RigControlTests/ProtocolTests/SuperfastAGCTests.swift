import Foundation
import Testing
@testable import RigControl

@Suite struct SuperfastAGCTests {
    @Test func stableCodableValueAndDescription() throws {
        let encoded = try JSONEncoder().encode(AGCSpeed.superfast)
        #expect(String(decoding: encoded, as: UTF8.self) == "\"SUPERFAST\"")
        #expect(try JSONDecoder().decode(AGCSpeed.self, from: encoded) == .superfast)
        #expect(AGCSpeed.superfast != .fast)
        #expect(AGCSpeed.superfast.description == "Superfast AGC")
    }

    @Test(arguments: [
        RadioDefinition.Elecraft.k2, .Elecraft.k3, .Elecraft.kx3, .Elecraft.k4,
        .Yaesu.ft991A, .Yaesu.ftdx10, .Kenwood.ts590SG, .Kenwood.ts890S,
    ])
    func unmappedFamiliesRejectBeforeAnyWrite(definition: RadioDefinition) async throws {
        let mock = MockTransport()
        let radio = definition.createProtocol(transport: mock)
        try await radio.connectAnsweringK2()
        let agc = try #require(radio as? any SupportsAGC)
        let before = await mock.recordedWrites.count
        await #expect(throws: RigError.self) { try await agc.setAGC(.superfast) }
        #expect(await mock.recordedWrites.count == before)
    }
}
