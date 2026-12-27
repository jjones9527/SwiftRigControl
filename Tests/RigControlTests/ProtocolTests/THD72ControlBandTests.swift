import Foundation
import Testing
@testable import RigControl

/// The TH-D72 / D74 / D75 control band (`BC`) at connect and on `v`, as
/// Hamlib ba5c3640c: `thd72_open` sends `BC 0` (thd72.c:149-160); the
/// TH-D74/D75 open is `kenwood_open` and rig_open then reads `BC` through
/// `thd74_get_vfo` (rig.c:2182, thd74.c:240-281); `get_vfo` reads `BC` and
/// expects `BC 0` / `BC 1` (thd72.c:218-258). Through v1.6.0 nothing was
/// sent at connect and `v` answered the band last selected through the
/// bridge (bench 2026-12-25, row 3.2: band B on the radio, bridge on A).
@Suite struct THD72ControlBandTests {

    private let parser = RigctldCommandParser()

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }

    /// A controller whose mock answers `script` before `connect()`.
    private func connected(_ radio: RadioDefinition, script: [String: String])
        async throws -> (RigController, RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        for (command, reply) in script { await mock.setResponse(for: Self.cr(command), response: Self.cr(reply)) }
        try await rig.connect()
        return (rig, RigctldCommandHandler(rigController: rig), mock)
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: parser))
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    @Test func thd72ConnectSelectsBandAAsHamlibOpenDoes() async throws {
        let (rig, handler, mock) = try await connected(.Kenwood.thd72A, script: ["BC 0": "BC 0", "BY 0": "BY 0,1"])
        #expect(await writes(mock) == ["BC 0\r"])
        #expect(await rig.lastSelectedVFO() == .a)
        await mock.reset()
        await mock.setResponse(for: Self.cr("BY 0"), response: Self.cr("BY 0,1"))
        #expect(try await run("\\get_dcd", handler).formatDefault() == "1\n")
        #expect(await writes(mock) == ["BY 0\r"])
    }

    @Test func vReadsTheControlBandAndUntargetedCommandsFollowIt() async throws {
        // The operator moves control to band B on the front panel after connect.
        let (_, handler, mock) = try await connected(.Kenwood.thd72A, script: ["BC 0": "BC 0"])
        await mock.reset()
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 1"))
        await mock.setResponse(for: Self.cr("BY 1"), response: Self.cr("BY 1,0"))
        #expect(try await run("v", handler).formatDefault() == "VFOB\n")
        #expect(try await run("\\get_dcd", handler).formatDefault() == "0\n")
        #expect(await writes(mock) == ["BC\r", "BY 1\r"])

        // And back to A.
        await mock.reset()
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 0"))
        await mock.setResponse(for: Self.cr("BY 0"), response: Self.cr("BY 0,0"))
        #expect(try await run("v", handler).formatDefault() == "VFOA\n")
        #expect(try await run("\\get_dcd", handler).formatDefault() == "0\n")
        #expect(await writes(mock) == ["BC\r", "BY 0\r"])
    }

    @Test(arguments: [RadioDefinition.Kenwood.thd74, .Kenwood.thd75])
    func thd74FamilyConnectReadsTheControlBand(radio: RadioDefinition) async throws {
        let (rig, handler, mock) = try await connected(
            radio, script: ["ID": "ID \(radio.model)", "AI": "AI 0", "BC": "BC 1"])
        // kenwood_open: `ID`, then `AI` (read off, so no `AI 0`), then the band.
        #expect(await writes(mock) == ["ID\r", "AI\r", "BC\r"])
        #expect(await rig.lastSelectedVFO() == .b)
        await mock.reset()
        await mock.setResponse(for: Self.cr("BY 1"), response: Self.cr("BY 1,1"))
        #expect(try await run("\\get_dcd", handler).formatDefault() == "1\n")
        #expect(await writes(mock) == ["BY 1\r"])
    }

    @Test func connectSucceedsWithBandAWhenTheRadioDoesNotAnswer() async throws {
        // No script: the mock's default reply is not a CR-terminated line.
        let (rig, _, mock) = try await connected(.Kenwood.thd72A, script: [:])
        #expect(await rig.isConnected)
        #expect(await writes(mock) == ["BC 0\r"])
        #expect(await rig.lastSelectedVFO() == .a)
    }

    @Test(arguments: ["BC 0,1", "BC 2", "BC", "?", "N"])
    func malformedControlBandIsRejected(reply: String) async throws {
        let (_, handler, mock) = try await connected(.Kenwood.thd72A, script: ["BC 0": "BC 0"])
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr(reply))
        #expect(try await run("v", handler).returnCode != .ok)
    }

    @Test func selectingBandBThenReadingStaysOnB() async throws {
        let (rig, _, mock) = try await connected(.Kenwood.thd72A, script: ["BC 0": "BC 0", "BC 1": "BC 1", "BC": "BC 1"])
        try await rig.selectVFO(.b)
        #expect(try await rig.currentVFO() == .b)
        #expect(await writes(mock) == ["BC 0\r", "BC 1\r", "BC\r"])
    }
}
