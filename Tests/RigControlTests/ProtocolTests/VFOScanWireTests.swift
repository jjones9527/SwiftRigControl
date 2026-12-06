import Foundation
import Testing
@testable import RigControl

/// VFO scan for the Kenwood-text and Yaesu newcat backends whose Hamlib
/// `scan_ops` is RIG_SCAN_VFO (`kenwood_scan`, `newcat_scan`).
@Suite struct VFOScanWireTests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    private func writes(_ radio: RadioDefinition, _ operation: (any SupportsScanning) async throws -> Void) async throws -> [String] {
        let mock = MockTransport()
        let proto = radio.createProtocol(transport: mock)
        try await proto.connect()
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID0670;"))
        try await operation(try #require(proto as? any SupportsScanning))
        return await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    @Test(arguments: [RadioDefinition.Kenwood.ts2000, .Kenwood.ts590S, .Kenwood.ts590SG, .Kenwood.ts570D,
                      .Kenwood.ts450S, .Kenwood.ts690S, .Kenwood.ts940S, .Lab599.tx500])
    func kenwoodUsesSC1AndSC0(radio: RadioDefinition) async throws {
        #expect(try await writes(radio) { try await $0.startScan(.vfo) }.first == "SC1;")
        #expect(try await writes(radio) { try await $0.stopScan() }.first == "SC0;")
    }

    @Test func ts990sUsesTwoDigits() async throws {
        #expect(try await writes(.Kenwood.ts990S) { try await $0.startScan(.vfo) }.first == "SC01;")
        #expect(try await writes(.Kenwood.ts990S) { try await $0.stopScan() }.first == "SC00;")
    }

    @Test(arguments: [RadioDefinition.Yaesu.ft991A, .Yaesu.ft450, .Yaesu.ft710, .Yaesu.ftdx10, .Yaesu.ft891])
    func newcatUsesSC1AndSC0(radio: RadioDefinition) async throws {
        #expect(try await writes(radio) { try await $0.startScan(.vfo) }.first == "SC1;")
        #expect(try await writes(radio) { try await $0.stopScan() }.first == "SC0;")
    }

    @Test func otherKindsAndUndeclaredRadiosWriteNothing() async throws {
        // Hamlib declares RIG_SCAN_VFO only; TS-480 and TS-890S declare no scan_ops at all.
        for radio in [RadioDefinition.Kenwood.ts2000, .Yaesu.ft991A] {
            for kind in ScanKind.allCases where kind != .vfo {
                await #expect(throws: RigError.self) {
                    _ = try await writes(radio) { try await $0.startScan(kind) }
                }
            }
        }
        for radio in [RadioDefinition.Kenwood.ts480SAT, .Kenwood.ts890S] {
            await #expect(throws: RigError.self) { _ = try await writes(radio) { try await $0.startScan(.vfo) } }
            await #expect(throws: RigError.self) { _ = try await writes(radio) { try await $0.stopScan() } }
        }
    }

    @Test func rigctldGSendsTheStartAndStopFrames() async throws {
        let rig = try RigController(radio: .Kenwood.ts2000, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID019;"))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.scan(function: "VFO", channel: 0)).returnCode == .ok)
        #expect(await handler.handle(.scan(function: "STOP", channel: 0)).returnCode == .ok)
        #expect(await handler.handle(.scan(function: "MEM", channel: 0)).returnCode != .ok)
        #expect(await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0.hasPrefix("SC") } == ["SC1;", "SC0;"])
    }
}
