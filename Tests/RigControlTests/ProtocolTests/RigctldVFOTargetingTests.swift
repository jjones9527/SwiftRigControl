import Foundation
import Testing
@testable import RigControl

/// rigctld VFO targeting: untargeted commands act on the current VFO and a
/// VFO token reaches commands that can honour it (Hamlib passes `vfo` to
/// every non-ARG_NOVFO action). Through v1.4.1 frequency and mode always
/// used VFO A and every token was discarded.
@Suite struct RigctldVFOTargetingTests {

    private let parser = RigctldCommandParser()

    private func dummy() async throws -> (RigController, RigctldCommandHandler) {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connectAnsweringK2()
        return (rig, RigctldCommandHandler(rigController: rig))
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: parser))
    }

    @Test func untargetedFrequencyFollowsTheSelectedVFO() async throws {
        let (rig, handler) = try await dummy()
        #expect(try await run("V VFOB", handler).returnCode == .ok)
        #expect(try await run("F 7074000", handler).returnCode == .ok)
        #expect(try await rig.frequency(vfo: .b, cached: false) == 7_074_000)
        #expect(try await rig.frequency(vfo: .a, cached: false) != 7_074_000)
        #expect(try await run("f", handler).data == ["7074000"])
    }

    @Test func explicitTargetReachesFrequencyAndMode() async throws {
        let (rig, handler) = try await dummy()
        #expect(try await run("F VFOB 10136000", handler).returnCode == .ok)
        #expect(try await rig.frequency(vfo: .b, cached: false) == 10_136_000)
        #expect(try await run("f VFOB", handler).data == ["10136000"])
        #expect(try await run("M VFOB CW 500", handler).returnCode == .ok)
        #expect(try await rig.mode(vfo: .b, cached: false) == .cw)
    }

    @Test func levelsRejectAnotherVFOInsteadOfChangingTheCurrentOne() async throws {
        let (_, handler) = try await dummy()
        let response = try await run("L VFOB AF 0.5", handler)
        #expect(response.returnCode != .ok)
        #expect(try await run("L VFOA AF 0.5", handler).returnCode == .ok)
        #expect(try await run("L currVFO AF 0.5", handler).returnCode == .ok)
    }

    @Test func unknownTargetIsAnInvalidParameter() async throws {
        let (_, handler) = try await dummy()
        #expect(try await run("f VFOC", handler).returnCode == .invalidParam)
    }

    @Test func k3VFOOpTargetsVFOB() async throws {
        let rig = try RigController(radio: .Elecraft.k3, connection: .mock)
        try await rig.connectAnsweringK2()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID017;".utf8))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(try await run("G VFOB UP", handler).returnCode == .ok)
        #expect(await mock.recordedWrites.first == Data("UPB;".utf8))
    }

    @Test func scanAndVFOOpRecogniseAVFOOnlyAheadOfTheirArguments() throws {
        #expect(try parser.parse("g MEM 0") == .scan(function: "MEM", channel: 0))
        #expect(try parser.parse("g VFOA MEM 0") == .scan(function: "MEM", channel: 0))
        #expect(try parser.parse("G VFOB UP") == .vfoOp(op: "UP"))
        #expect(try RigctldRequest.parse("g MEM 0", parser: parser).vfo == nil)
        #expect(try RigctldRequest.parse("G VFOB UP", parser: parser).vfo == "VFOB")
    }
}
