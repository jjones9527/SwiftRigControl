import Foundation
import Testing
@testable import RigControl

/// Hamlib `rig_set_split_freq` enables split before writing the transmit
/// VFO (rig.c:4908-4925), and `tmd710_set_vfo` selects a band with
/// `VM n,0` + `BC n,n` (tmd710.c:1960-2010).
@Suite struct SplitFrequencyAndTMVFOTests {

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }

    @Test func rigctldSplitFrequencyEnablesSplitWhenOff() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        #expect(try await rig.isSplitEnabled() == false)
        let response = await RigctldCommandHandler(rigController: rig).handle(.setSplitFrequency(hz: 14_076_000))
        #expect(response.returnCode == .ok)
        #expect(try await rig.isSplitEnabled())
        #expect(try await rig.frequency(vfo: .b, cached: false) == 14_076_000)
    }

    private func tmD710() async throws -> (MockSerialTransport, RigController) {
        let rig = try RigController(radio: .Kenwood.tmD710, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (mock, rig)
    }

    @Test func tmD710SelectsBandWithVMThenBC() async throws {
        let (mock, rig) = try await tmD710()
        await mock.setResponse(for: Self.cr("VM 1,0"), response: Self.cr("VM 1,0"))
        await mock.setResponse(for: Self.cr("BC 1,1"), response: Self.cr("BC 1,1"))
        try await rig.selectVFO(.b)
        #expect(await mock.recordedWrites == [Self.cr("VM 1,0"), Self.cr("BC 1,1")])
    }

    @Test func tmD710RejectionStopsBeforeMovingControl() async throws {
        let (mock, rig) = try await tmD710()
        await mock.setResponse(for: Self.cr("VM 0,0"), response: Self.cr("?"))
        await #expect(throws: RigError.self) { try await rig.selectVFO(.a) }
        #expect(await mock.recordedWrites == [Self.cr("VM 0,0")])
    }

    @Test func tmD710ReportsControlBand() async throws {
        let (mock, rig) = try await tmD710()
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 1,0"))
        // tmd710_get_vfo also reads the band's mode (tmd710.c:731-772).
        await mock.setResponse(for: Self.cr("VM 1"), response: Self.cr("VM 1,0"))
        #expect(try await rig.currentVFO() == .b)
        #expect(await mock.recordedWrites == [Self.cr("BC"), Self.cr("VM 1")])
        #expect(await RigctldCommandHandler(rigController: rig).handle(.getVFO).data == ["VFOB"])
    }
}
