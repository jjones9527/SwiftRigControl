import Foundation
import Testing
@testable import RigControl

/// The bridge's split cache as Hamlib `ba5c3640c` keeps it
/// (RigctldCommandHandler+SplitRouting): `s` answered from the cache, and `X`
/// turning split on. Expected answers are rigctl's against an ACK CI-V fake
/// and `-m 1` (2026-12-26).
@Suite struct RigctldSplitRoutingTests {

    private let parser = RigctldCommandParser()

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: parser))
    }

    private func make(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockTransport, UInt8) {
        let mock = MockTransport()
        let rig = try RigController(radio: radio, transport: mock)
        try await rig.connect()
        await mock.reset()
        let address = await (rig.rawProtocol as? IcomCIVProtocol)?.civAddress ?? 0
        return (RigctldCommandHandler(rigController: rig), mock, address)
    }

    private static func frame(_ address: UInt8, _ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD])
    }

    // MARK: - Cache-only backends

    /// IC-7200 (no `get_split_vfo`): `0 None` before any `S`, with nothing
    /// sent even though the radio has split on; then whatever `S` set.
    @Test func cacheOnlyIcomAnswersNoneThenTheLastSplit() async throws {
        let (handler, mock, address) = try await make(.Icom.ic7200())
        await mock.setResponse(for: Self.frame(address, [0x0F]), response: Data([0xFE, 0xFE, 0xE0, address, 0x0F, 0x01, 0xFD]))
        #expect(try await run("s", handler).data == ["0", "None"])
        #expect(await mock.recordedWrites.isEmpty)
        #expect(try await run("S 1 VFOB", handler).returnCode == .ok)
        await handler.setSplitRoutingWindow(.zero)  // no timeout on these
        await mock.reset()
        #expect(try await run("s", handler).data == ["1", "VFOB"])
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// The dummy (`-m 1`): `0 None`, `1 VFOB` after `X USB 0`, then `S`.
    @Test func dummyAnswersItsOwnSplitState() async throws {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        await handler.setSplitRoutingWindow(.zero)
        #expect(try await run("s", handler).data == ["0", "None"])
        #expect(try await run("X USB 0", handler).returnCode == .ok)
        #expect(try await run("s", handler).data == ["1", "VFOB"])
        #expect(try await run("S 0 VFOA", handler).returnCode == .ok)
        #expect(try await run("s", handler).data == ["0", "VFOA"])
        #expect(try await rig.isSplitEnabled() == false)
    }

    // MARK: - The cache window

    /// IC-7300: within the window `s` repeats `S` and `I` without `0F`;
    /// outside it reads the radio as before.
    @Test func splitReadsAreCachedForTheWindow() async throws {
        let (handler, mock, address) = try await make(.Icom.ic7300())
        let splitOn = Data([0xFE, 0xFE, 0xE0, address, 0x0F, 0x01, 0xFD])
        #expect(try await run("S 0 VFOA", handler).returnCode == .ok)
        await mock.reset()
        await mock.setResponse(for: Self.frame(address, [0x0F]), response: splitOn)
        #expect(try await run("s", handler).data == ["0", "VFOA"])
        #expect(await mock.recordedWrites.isEmpty)

        #expect(try await run("I 14100000", handler).returnCode == .ok)
        await mock.reset()
        await mock.setResponse(for: Self.frame(address, [0x0F]), response: splitOn)
        #expect(try await run("s", handler).data == ["1", "VFOB"])
        #expect(await mock.recordedWrites.isEmpty)

        await handler.setSplitRoutingWindow(.zero)
        #expect(try await run("s", handler).data == ["1", "VFOB"])
        #expect(await mock.recordedWrites == [Self.frame(address, [0x0F])])
    }

    /// `S` publishes the TX VFO as Hamlib's vfo_fixup names it: IC-7300
    /// `S 1 Sub` is `1 VFOB`, IC-7600 `S 1 VFOB` is `1 Sub`, `S 0 Main` `0 Main`.
    @Test(arguments: [(RadioDefinition.Icom.ic7300(), "S 1 Sub", ["1", "VFOB"]),
                      (.Icom.ic7300(), "S 0 VFOB", ["0", "VFOB"]),
                      (.Icom.ic7600(), "S 1 VFOB", ["1", "Sub"]),
                      (.Icom.ic7600(), "S 0 Main", ["0", "Main"])])
    func splitPublishesTheFixedUpVFO(radio: RadioDefinition, line: String, expected: [String]) async throws {
        let (handler, mock, _) = try await make(radio)
        #expect(try await run(line, handler).returnCode == .ok)
        await mock.reset()
        #expect(try await run("s", handler).data == expected)
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// Main / Sub-only Yaesus publish Main / Sub, as one rigctl session
    /// against simftdx101 (FTDX-101D) prints from the cache: `S 1 VFOB`, `s`
    /// `1 Sub`; `S 0 VFOA`, `s` `0 Main`. A / B Yaesus keep VFOA / VFOB
    /// (simft710: `1 VFOB`, `0 VFOA`).
    @Test(arguments: [(RadioDefinition.Yaesu.ftdx101D, ["1", "Sub"], ["0", "Main"]),
                      (.Yaesu.ftdx101MP, ["1", "Sub"], ["0", "Main"]),
                      (.Yaesu.ft710, ["1", "VFOB"], ["0", "VFOA"])])
    func yaesuPublishesItsVFONames(radio: RadioDefinition, on: [String], off: [String]) async throws {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(try await run("S 1 VFOB", handler).returnCode == .ok)
        await mock.reset()
        #expect(try await run("s", handler).data == on)
        #expect(try await run("S 0 VFOA", handler).returnCode == .ok)
        await mock.reset()
        #expect(try await run("s", handler).data == off)
        #expect(await mock.recordedWrites.isEmpty)
    }

    // MARK: - `X` turns split on

    /// IC-7300 `X USB 0`: `0F 01` before the `26 01` write, once.
    @Test func splitModeTurnsSplitOnOnce() async throws {
        let (handler, mock, address) = try await make(.Icom.ic7300())
        let set = Self.frame(address, [0x26, 0x01, 0x01, 0x00, 0x01])
        #expect(try await run("X USB 0", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [Self.frame(address, [0x0F, 0x01]), set])
        await mock.reset()
        #expect(try await run("X USB 0", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [set])
        // Hamlib's current VFO is still unknown: `otherVFO` (rigctl, 2026-12-27).
        #expect(try await run("s", handler).data == ["1", "otherVFO"])
    }

    /// With split on in the cache (`S 1 VFOB`), `X` writes only the mode.
    @Test func splitModeKeepsSplitAlreadyOn() async throws {
        let (handler, mock, address) = try await make(.Icom.ic7300())
        #expect(try await run("S 1 VFOB", handler).returnCode == .ok)
        await mock.reset()
        #expect(try await run("X USB 0", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [Self.frame(address, [0x26, 0x01, 0x01, 0x00, 0x01])])
    }

    /// IC-9700 outside satellite mode: the satellite-mode read and `0F 01`
    /// first, as `S 1 VFOB` (Hamlib: `16 5A`, `0F 01`, `26 01`, `26 01 ...`).
    @Test func ic9700SplitModeReadsSatelliteModeAndTurnsSplitOn() async throws {
        let (handler, mock, address) = try await make(.Icom.ic9700())
        await mock.setResponse(for: Self.frame(address, [0x16, 0x5A]),
                               response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x5A, 0x00, 0xFD]))
        #expect(try await run("X USB 0", handler).returnCode == .ok)
        let writes = await mock.recordedWrites
        #expect(Array(writes.prefix(2)) == [Self.frame(address, [0x16, 0x5A]), Self.frame(address, [0x0F, 0x01])])
        #expect(writes.dropFirst(2).allSatisfy { $0 != Self.frame(address, [0x0F, 0x01]) })
    }

    /// IC-9100 / IC-9700 after `V Main`: split on with VFO B as TX, never
    /// satellite mode on (Hamlib's `otherVFO` is not Main / Sub there).
    @Test(arguments: [RadioDefinition.Icom.ic9100(), .Icom.ic9700()])
    func satelliteModelsNeverSwitchSatelliteModeForSplitMode(radio: RadioDefinition) async throws {
        let (handler, mock, address) = try await make(radio)
        #expect(try await run("V Main", handler).returnCode == .ok)
        await mock.reset()
        await mock.setResponse(for: Self.frame(address, [0x16, 0x5A]),
                               response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x5A, 0x00, 0xFD]))
        _ = try await run("X USB 0", handler)
        let writes = await mock.recordedWrites
        #expect(Array(writes.prefix(2)) == [Self.frame(address, [0x16, 0x5A]), Self.frame(address, [0x0F, 0x01])])
        #expect(!writes.contains(Self.frame(address, [0x16, 0x5A, 0x01])))
    }

    /// The K3 turns split on after the mode. The K4 never does:
    /// ElecraftK4HamlibDec2026Tests.
    @Test func k3TurnsSplitOnAfterTheMode() async throws {
        let k3 = try RigController(radio: .Elecraft.k3, connection: .mock)
        try await k3.connectAnsweringK2()
        let k3Mock = try #require(await k3.rawProtocol.transport as? MockSerialTransport)
        await k3Mock.reset()
        await k3Mock.setResponse(for: Data("ID;".utf8), response: Data("ID017;".utf8))
        await k3Mock.setResponse(for: Data("MD$;".utf8), response: Data("MD$2;".utf8))
        await k3Mock.setResponse(for: Data("FT;".utf8), response: Data("FT1;".utf8))
        let k3Handler = RigctldCommandHandler(rigController: k3)
        #expect(try await run("X USB 0", k3Handler).returnCode == .ok)
        let sent = await k3Mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
        #expect(sent.first?.hasPrefix("MD$") == true)
        // Hamlib's simk3: `MD$2;` ... `FT;`, `FT1;`. Split is already on here
        // (`FT1;` answers `FT;`), so the K3 split path reads it and stops; its
        // `FT1;` write is ElecraftK3 split coverage.
        #expect(sent.first == "MD$2;")
        #expect(sent.last == "FT;")
        #expect(!sent.contains("FT1;"))
        await k3Mock.reset()
        #expect(try await run("s", k3Handler).data == ["1", "VFOB"])
        #expect(await k3Mock.recordedWrites.isEmpty)
    }
}
