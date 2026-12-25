import Foundation
import Testing
@testable import RigControl

/// TH-D72 split, as Hamlib ba5c3640c models it: a backend flag
/// (`priv->split`) set by `thd72_set_split_vfo` (thd72.c:260-302) that makes
/// `thd72_set_ptt` key band B (thd72.c:193-216). The radio answers `BC` with
/// `BC n` (bench 2026-12-25), which has no split field; through v1.6.0
/// `getSplit` parsed `BC n,m` and threw `invalidResponse` on the real radio.
@Suite struct THD72SplitTests {

    private let parser = RigctldCommandParser()

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }

    private static let replies = [
        "BC 0": "BC 0", "BC 1": "BC 1", "BC": "BC 0",
        "VMC 0,0": "VMC 0,0", "VMC 1,0": "VMC 1,0", "TX": "TX 0", "RX": "RX",
    ]

    /// Clears the recorded writes and scripts the radio's replies again.
    private static func rescript(_ mock: MockSerialTransport) async {
        await mock.reset()
        for (command, reply) in replies {
            await mock.setResponse(for: cr(command), response: cr(reply))
        }
    }

    private func connected() async throws -> (RigController, RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: .Kenwood.thd72A, connection: .mock)
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await Self.rescript(mock)
        try await rig.connect()
        await Self.rescript(mock)
        return (rig, RigctldCommandHandler(rigController: rig), mock)
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> String {
        await handler.handle(try RigctldRequest.parse(line, parser: parser)).formatDefault()
    }

    @Test func getSplitOnAHealthyRadioIsOffAndSendsNothing() async throws {
        let (rig, handler, mock) = try await connected()
        #expect(try await rig.isSplitEnabled() == false)
        #expect(try await run("s", handler) == "0\nVFOA\n")
        #expect(await writes(mock).isEmpty)
    }

    @Test func splitOnReportsOnAndKeysBandB() async throws {
        let (rig, handler, mock) = try await connected()
        #expect(try await run("S 1 VFOB", handler) == "RPRT 0\n")
        #expect(await writes(mock) == ["VMC 0,0\r", "VMC 1,0\r", "BC 1\r"])
        #expect(try await run("s", handler) == "1\nVFOB\n")

        await Self.rescript(mock)
        try await rig.setPTT(true)
        try await rig.setPTT(false)
        #expect(await writes(mock) == ["BC 1\r", "TX\r", "RX\r"])
    }

    @Test func splitOffKeysBandAAgain() async throws {
        let (rig, _, mock) = try await connected()
        try await rig.setSplit(true)
        try await rig.setSplit(false)
        #expect(try await rig.isSplitEnabled() == false)

        await Self.rescript(mock)
        try await rig.setPTT(true)
        #expect(await writes(mock) == ["BC 0\r", "TX\r"])
    }

    @Test func reconnectStartsWithSplitOff() async throws {
        let (rig, _, _) = try await connected()
        try await rig.setSplit(true)
        await rig.disconnect()
        try await rig.connect()
        #expect(try await rig.isSplitEnabled() == false)
    }

    @Test(arguments: [RadioDefinition.Kenwood.thd74, .Kenwood.thd75])
    func thd74FamilyHasNoSplit(radio: RadioDefinition) async throws {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        await #expect(throws: RigError.self) { try await rig.isSplitEnabled() }
    }
}
