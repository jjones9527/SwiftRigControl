import Foundation
import Testing
@testable import RigControl

/// `S` repeating the cached split state sends nothing, as Hamlib
/// `ba5c3640c` ("split already on, ignoring", `rig.c:6628-6636`). Expected
/// traffic is one rigctl process per sequence against a CI-V fake and the
/// Kenwood / Yaesu simulators (2026-12-27).
@Suite struct RigctldSplitRepeatTests {

    private let parser = RigctldCommandParser()

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: parser))
    }

    private func make(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockTransport, UInt8) {
        let mock = MockTransport()
        let rig = try RigController(radio: radio, transport: mock)
        try await rig.connect()
        await mock.reset()
        let address = try #require(await (rig.rawProtocol as? IcomCIVProtocol)?.civAddress)
        await mock.setResponse(for: Self.frame(address, [0x16, 0x5A]),
                               response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x5A, 0x00, 0xFD]))
        return (RigctldCommandHandler(rigController: rig), mock, address)
    }

    private static func frame(_ address: UInt8, _ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD])
    }

    /// IC-7300: `S 1 VFOB` twice, `S 0 VFOA` twice; each second one sends nothing.
    @Test(arguments: ["S 1 VFOB", "S 0 VFOA", "S 1 Sub"])
    func icomRepeatSendsNothing(line: String) async throws {
        let (handler, mock, _) = try await make(.Icom.ic7300())
        #expect(try await run(line, handler).returnCode == .ok)
        #expect(await !mock.recordedWrites.isEmpty)
        await mock.reset()
        #expect(try await run(line, handler).returnCode == .ok)
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// A different state, or another receive VFO selected in between, sends.
    @Test func changesSendAgain() async throws {
        let (handler, mock, address) = try await make(.Icom.ic7300())
        #expect(try await run("S 1 VFOB", handler).returnCode == .ok)
        await mock.reset()
        #expect(try await run("S 0 VFOB", handler).returnCode == .ok)
        #expect(await mock.recordedWrites.contains(Self.frame(address, [0x0F, 0x00])))
        #expect(try await run("S 1 VFOB", handler).returnCode == .ok)
        #expect(try await run("V VFOB", handler).returnCode == .ok)
        await mock.reset()
        #expect(try await run("S 1 VFOB", handler).returnCode == .ok)
        #expect(await mock.recordedWrites.contains(Self.frame(address, [0x0F, 0x01])))
    }

    /// The ignored repeat does not refresh the cache time: `s` reads the
    /// radio once the first `S` has aged out.
    @Test func repeatKeepsTheCacheTime() async throws {
        let (handler, mock, address) = try await make(.Icom.ic7300())
        await handler.setSplitRoutingWindow(.milliseconds(150))
        #expect(try await run("S 1 VFOB", handler).returnCode == .ok)
        try await Task.sleep(for: .milliseconds(200))
        #expect(try await run("S 1 VFOB", handler).returnCode == .ok)
        await mock.reset()
        await mock.setResponse(for: Self.frame(address, [0x0F]),
                               response: Data([0xFE, 0xFE, 0xE0, address, 0x0F, 0x01, 0xFD]))
        #expect(try await run("s", handler).data == ["1", "VFOB"])
        #expect(await mock.recordedWrites == [Self.frame(address, [0x0F])])
    }

    /// IC-9700: `S 1 VFOB` repeated sends nothing; `S 0 VFOA` publishes
    /// `currVFO` as TX, so its repeat sends `16 5A`, `0F 00` again.
    @Test func ic9700RepeatsOnlySplitOn() async throws {
        let (handler, mock, address) = try await make(.Icom.ic9700())
        #expect(try await run("S 0 VFOA", handler).returnCode == .ok)
        await mock.reset()
        #expect(try await run("S 0 VFOA", handler).returnCode == .ok)
        #expect(await mock.recordedWrites.last == Self.frame(address, [0x0F, 0x00]))
        #expect(try await run("S 1 VFOB", handler).returnCode == .ok)
        await mock.reset()
        #expect(try await run("S 1 VFOB", handler).returnCode == .ok)
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// Text-protocol radios: TS-590SG (`FR0;FT1;` once), FTDX-101D (`ST1;` once).
    @Test(arguments: ["TS-590SG", "FTDX-101D"])
    func textRadiosRepeatSendsNothing(model: String) async throws {
        let radio: RadioDefinition = model == "TS-590SG" ? .Kenwood.ts590SG : .Yaesu.ftdx101D
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID023;".utf8))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(try await run("S 1 VFOB", handler).returnCode == .ok)
        await mock.reset()
        #expect(try await run("S 1 VFOB", handler).returnCode == .ok)
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// The K3 returns before Hamlib's check: every `S` reaches the radio.
    @Test func k3AlwaysSends() async throws {
        let k3 = try RigController(radio: .Elecraft.k3, connection: .mock)
        try await k3.connectAnsweringK2()
        let mock = try #require(await k3.rawProtocol.transport as? MockSerialTransport)
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT0;".utf8))
        let handler = RigctldCommandHandler(rigController: k3)
        #expect(try await run("S 0 VFOA", handler).returnCode == .ok)
        await mock.reset()
        await mock.setResponse(for: Data("FT;".utf8), response: Data("FT0;".utf8))
        #expect(try await run("S 0 VFOA", handler).returnCode == .ok)
        #expect(await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.contains("FT;"))
    }
}
