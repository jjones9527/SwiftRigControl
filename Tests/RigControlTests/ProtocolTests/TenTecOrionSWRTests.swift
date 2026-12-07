import Foundation
import Testing
@testable import RigControl

/// Orion, Orion II and Eagle SWR (`tt565_get_level`, orion.c:1409-1476). Mock-tested only.
@Suite struct TenTecOrionSWRTests {
    private func swr(_ definition: RadioDefinition, reply: String) async throws -> (MeterReading, [Data]) {
        let mock = MockTransport()
        let radio = try #require(definition.createProtocol(transport: mock) as? TenTecOrionProtocol)
        try await radio.connect()
        await mock.reset()
        await mock.setChunkedResponse([Data((reply + "\r").utf8)])
        let reading = try await radio.getSWR()
        return (reading, await mock.recordedWrites)
    }

    @Test(arguments: [RadioDefinition.TenTec.orion, .TenTec.orionII])
    func transmitSWRIsTheLastFieldOver256(definition: RadioDefinition) async throws {
        let (reading, writes) = try await swr(definition, reply: "@STF050R005S384")
        #expect(reading.swrRatio == 1.5)
        #expect(writes == [Data("?S\r".utf8)])
    }

    @Test func orionReportsHighSWRBelowOne() async throws {
        #expect(try await swr(.TenTec.orion, reply: "@STF050R005S100").0.swrRatio == 9.99)
    }

    @Test func receivingReportsZero() async throws {
        #expect(try await swr(.TenTec.orionII, reply: "@SRM050S030").0.swrRatio == 0)
    }

    @Test(arguments: ["@XTF050R005S384", "@ST", "@STF050R005"])
    func orionRejectsMalformedStatus(reply: String) async throws {
        await #expect(throws: RigError.invalidResponse) { _ = try await swr(.TenTec.orion, reply: reply) }
    }

    @Test func eagleComputesFromForwardAndReflectedPower() async throws {
        // 100 W forward, 4 W reflected (R40 is x10): ratio 0.2 -> (1 + 0.2) / (1 - 0.2) = 1.5.
        let ratio = try #require(try await swr(.TenTec.eagle, reply: "@STF100R40").0.swrRatio)
        #expect(abs(ratio - 1.5) < 1e-9)
    }

    @Test func eagleNoForwardPowerAndEqualPowerReportHighSWR() async throws {
        #expect(try await swr(.TenTec.eagle, reply: "@STF0R0").0.swrRatio == 9.99)
        #expect(try await swr(.TenTec.eagle, reply: "@STF5R50").0.swrRatio == 9.99)
        #expect(try await swr(.TenTec.eagle, reply: "@SRM016").0.swrRatio == 0)
    }

    @Test func otherTenTecRadiosKeepNoSWR() {
        #expect(RadioDefinition.TenTec.orion.capabilities.supportsSWRMeter)
        #expect(!RadioDefinition.TenTec.pegasus.capabilities.supportsSWRMeter)
    }
}

/// Jupiter (TT-538) SWR, `tt538_get_level` (jupiter.c:771-818). Mock-tested only.
@Suite struct TenTecJupiterSWRTests {
    private func swr(forward: UInt8, reflected: UInt8) async throws -> (MeterReading, [Data]) {
        let mock = MockTransport()
        let radio = try #require(RadioDefinition.TenTec.jupiter.createProtocol(transport: mock) as? TenTecLegacyProtocol)
        try await radio.connect()
        await mock.reset()
        await mock.setChunkedResponse([Data([0x46, forward, 0x0D]), Data([0x52, reflected, 0x0D])])
        return (try await radio.getSWR(), await mock.recordedWrites)
    }

    @Test func swrIsOneOverOneMinusTheReflectedRatio() async throws {
        let (reading, writes) = try await swr(forward: 100, reflected: 50)
        #expect(reading.swrRatio == 2.0)
        #expect(writes == [Data([0x3F, 0x46, 0x0D]), Data([0x3F, 0x52, 0x0D])])
    }

    @Test func ratioAboveNinetyPercentIsTen() async throws {
        #expect(try await swr(forward: 100, reflected: 95).0.swrRatio == 10)
        #expect(try await swr(forward: 0, reflected: 5).0.swrRatio == 10)
    }

    @Test func noPowerAtAllIsOne() async throws {
        #expect(try await swr(forward: 0, reflected: 0).0.swrRatio == 1)
    }

    @Test func pegasusAndTheJupiterAdvertiseAccordingToHamlib() async throws {
        #expect(RadioDefinition.TenTec.jupiter.capabilities.supportsSWRMeter)
        #expect(!RadioDefinition.TenTec.pegasus.capabilities.supportsSWRMeter)
        let mock = MockTransport()
        let pegasus = try #require(RadioDefinition.TenTec.pegasus.createProtocol(transport: mock) as? TenTecLegacyProtocol)
        try await pegasus.connect()
        await #expect(throws: RigError.self) { _ = try await pegasus.getSWR() }
    }
}
