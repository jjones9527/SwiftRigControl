import Foundation
import Testing
@testable import RigControl

/// Kenwood-family SLOPE_LOW / SLOPE_HIGH. Expected frames are the ones
/// Hamlib 49d0aeb sends after `V VFOA M <mode> 0` (hamlib-set-matrix.py,
/// simkenwood and simts590), where Hamlib's cached mode is known.
@Suite struct KenwoodSlopeTests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    private func make(_ radio: RadioDefinition, mode: String, dataFilter: Int? = nil) async throws
        -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID019;"))
        await mock.setResponse(for: Self.ascii("MD;"), response: Self.ascii("MD\(mode);"))
        await mock.setResponse(for: Self.ascii("DA;"), response: Self.ascii("DA0;"))
        if let dataFilter {
            await mock.setResponse(for: Self.ascii("EX0450000;"), response: Self.ascii("EX0450000\(dataFilter);"))
        }
        return (rig, mock)
    }

    /// Set frames only: drops the ID; confirmation and mode/menu reads.
    private func sets(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
            .filter { !["ID;", "MD;", "DA;", "EX0450000;"].contains($0) }
    }

    @Test func ts2000MapsHzThroughTheSSBTable() async throws {
        let (rig, mock) = try await make(.Kenwood.ts2000, mode: "2")
        try await rig.setLevel(.slopeLow, value: 300)
        try await rig.setLevel(.slopeHigh, value: 2500)
        #expect(await sets(mock) == ["SL04;", "SH06;"])
    }

    @Test func ts2000LowAbove1000IsRefusedBeforeIO() async throws {
        let (rig, mock) = try await make(.Kenwood.ts2000, mode: "2")
        await #expect(throws: RigError.self) { try await rig.setLevel(.slopeLow, value: 1200) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func modeWithoutTableRowsFallsBackToRawIndex() async throws {
        let (rig, mock) = try await make(.Kenwood.ts2000, mode: "3")   // CW
        try await rig.setLevel(.slopeLow, value: 5)
        #expect(await sets(mock) == ["SL05;"])
        await #expect(throws: RigError.self) { try await rig.setLevel(.slopeLow, value: 300) }
    }

    @Test func ts480UsesLastRowAboveTheTableAndReadsTheDataMenu() async throws {
        let (rig, mock) = try await make(.Kenwood.ts480SAT, mode: "2", dataFilter: 0)
        try await rig.setLevel(.slopeLow, value: 1200)
        try await rig.setLevel(.slopeHigh, value: 2500)
        #expect(await sets(mock) == ["SL11;", "SH08;"])
        #expect(await mock.recordedWrites.contains(Self.ascii("EX0450000;")))
    }

    @Test func ts480DataFilterSelectsTheDataRows() async throws {
        let (rig, mock) = try await make(.Kenwood.ts480SAT, mode: "2", dataFilter: 1)
        try await rig.setLevel(.slopeLow, value: 300)   // 50, 100, 250, 500 ...
        #expect(await sets(mock) == ["SL03;"])
    }

    @Test func ts590AMUsesTheAMRows() async throws {
        let (rig, mock) = try await make(.Kenwood.ts590S, mode: "5")
        try await rig.setLevel(.slopeHigh, value: 2500)
        try await rig.setLevel(.slopeLow, value: 150)
        #expect(await sets(mock) == ["SH00;", "SL02;"])
    }

    @Test func readbackMapsTheIndexToHz() async throws {
        let (rig, mock) = try await make(.Kenwood.ts2000, mode: "2")
        await mock.setResponse(for: Self.ascii("SL;"), response: Self.ascii("SL04;"))
        await mock.setResponse(for: Self.ascii("SH;"), response: Self.ascii("SH06;"))
        #expect(try await rig.level(.slopeLow) == 300)
        #expect(try await rig.level(.slopeHigh) == 2600)
    }

    @Test func tabledReadbackInAnUnmatchedModeFails() async throws {
        let (rig, mock) = try await make(.Kenwood.ts2000, mode: "3")   // CW
        await mock.setResponse(for: Self.ascii("SL;"), response: Self.ascii("SL04;"))
        await #expect(throws: RigError.self) { _ = try await rig.level(.slopeLow) }
    }

    @Test func thetisSendsRawIndexes() async throws {
        let (rig, mock) = try await make(.Flex.thetis, mode: "1")
        try await rig.setLevel(.slopeLow, value: 20)
        #expect(await sets(mock) == ["SL20;"])
        await #expect(throws: RigError.self) { try await rig.setLevel(.slopeLow, value: 21) }
        await mock.setResponse(for: Self.ascii("SH;"), response: Self.ascii("SH07;"))
        #expect(try await rig.level(.slopeHigh) == 7)
    }

    /// Flex 6000: level_gran 10-1000 / 1000-5000 meets the raw 0-20
    /// fallback only for SLOPE_LOW 10-20.
    @Test func flex6000OnlyOffersTheReachableSlopeWrites() async throws {
        let (rig, mock) = try await make(.Flex.flex6000, mode: "1")
        #expect(await rig.writableHamlibLevels.contains(.slopeLow))
        #expect(!(await rig.writableHamlibLevels.contains(.slopeHigh)))
        #expect(await rig.readableHamlibLevels.contains(.slopeHigh))
        try await rig.setLevel(.slopeLow, value: 15)
        #expect(await sets(mock) == ["SL15;"])
        await #expect(throws: RigError.self) { try await rig.setLevel(.slopeLow, value: 5) }
    }

    @Test func modelsHamlibRefusesAreNotOffered() async throws {
        let rig = try RigController(radio: .Kenwood.ts570D, connection: .mock)
        #expect(!(await rig.writableHamlibLevels.contains(.slopeLow)))
        #expect(!(await rig.readableHamlibLevels.contains(.slopeHigh)))
    }
}
