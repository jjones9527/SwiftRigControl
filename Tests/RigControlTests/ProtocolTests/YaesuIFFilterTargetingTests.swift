import Foundation
import Testing
@testable import RigControl

/// Receiver-targeted newcat `SH` (Hamlib `dcd9013`, newcat_set_rx_bandwidth /
/// newcat_get_rx_bandwidth). The FTX-1 used to write Sub's width to Main.
@Suite struct YaesuIFFilterTargetingTests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    private func connect(_ radio: RadioDefinition) async throws -> (MockTransport, YaesuCATProtocol) {
        let mock = MockTransport()
        let proto = try #require(radio.createProtocol(transport: mock) as? YaesuCATProtocol)
        try await proto.connect()
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID0840;"))
        return (mock, proto)
    }

    private func sets(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
    }

    @Test func ftx1WritesSubWidthToSub() async throws {
        let (mock, ftx1) = try await connect(.Yaesu.ftx1)
        try await ftx1.setIFFilter(.filter3, vfo: .sub)
        try await ftx1.setIFFilter(.filter3, vfo: .main)
        #expect(await sets(mock) == ["SH1002;", "SH0002;"])
    }

    @Test func ftx1ReadsSubWidthFromSub() async throws {
        let (mock, ftx1) = try await connect(.Yaesu.ftx1)
        await mock.setResponse(for: Self.ascii("SH1;"), response: Self.ascii("SH1002;"))
        #expect(try await ftx1.getIFFilter(vfo: .sub) == .filter3)
        #expect(await sets(mock) == ["SH1;"])
    }

    @Test func ftdx101UsesTheReceiverDigit() async throws {
        let (mock, ftdx101) = try await connect(.Yaesu.ftdx101D)
        try await ftdx101.setIFFilter(.filter1, vfo: .sub)
        #expect(await sets(mock) == ["SH1107;"])
    }

    @Test(arguments: [RadioDefinition.Yaesu.ftdx10, .Yaesu.ft991A])
    func singleTargetRadiosRejectSubBeforeWriting(radio: RadioDefinition) async throws {
        let (mock, proto) = try await connect(radio)
        await #expect(throws: RigError.self) { try await proto.setIFFilter(.filter1, vfo: .b) }
        await #expect(throws: RigError.self) { _ = try await proto.getIFFilter(vfo: .b) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func mainReceiverWireBytesAreUnchanged() async throws {
        let (mock, ftx1) = try await connect(.Yaesu.ftx1)
        try await ftx1.setIFFilter(.filter1)
        #expect(await sets(mock) == ["SH0007;"])
    }
}
