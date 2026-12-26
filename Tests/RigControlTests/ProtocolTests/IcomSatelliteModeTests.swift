import Foundation
import Testing
@testable import RigControl

/// IC-9100 satellite mode: A / Main select `07 D0` and B / Sub `07 D1`, as
/// Hamlib's `ic9700_set_vfo` does in satellite mode (`ic9700.c:558-576`,
/// `ba5c3640c`; IcomCIVProtocol+SatelliteMode). Measured with rigctl `-o`
/// against a CI-V fake answering `16 5A` with `01` (2026-12-25): `V VFOA` /
/// `V Main` `07 D0`, `V VFOB` / `V Sub` `07 D1`, `F VFOB 435000000`
/// `07 D1`, `05 00 00 00 35 04`; `V SubA` / `V MainB` / `V SubB` `RPRT -1`.
/// The IC-910H keeps `07 00` / `07 01`: Hamlib never caches its satellite
/// mode (`ic910.c:146-163`; after `U SATMODE 1`, `V VFOB` is `07 01`).
@Suite struct IcomSatelliteModeTests {

    private let parser = RigctldCommandParser()

    private func make(_ radio: RadioDefinition, satelliteMode: UInt8? = nil) async throws
        -> (IcomCIVProtocol, RigctldCommandHandler, MockTransport, (([UInt8]) -> Data)) {
        let mock = MockTransport()
        let rig = try RigController(radio: radio, transport: mock)
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let address = await proto.civAddress
        let frame = { (body: [UInt8]) in Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
        if let satelliteMode {
            await mock.setResponse(for: frame([0x16, 0x5A]),
                                   response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x5A, satelliteMode, 0xFD]))
        }
        try await rig.connect()
        await mock.reset()
        return (proto, RigctldCommandHandler(rigController: rig), mock, frame)
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: parser))
    }

    /// Hamlib reads satellite mode at open (`icom.c:1200-1205`).
    @Test(arguments: [UInt8(0x00), 0x01])
    func ic9100ReadsSatelliteModeAtConnect(state: UInt8) async throws {
        let mock = MockTransport()
        let rig = try RigController(radio: .Icom.ic9100(), transport: mock)
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let read = Data([0xFE, 0xFE, 0x7C, 0xE0, 0x16, 0x5A, 0xFD])
        await mock.setResponse(for: read, response: Data([0xFE, 0xFE, 0xE0, 0x7C, 0x16, 0x5A, state, 0xFD]))
        try await rig.connect()
        #expect(await mock.recordedWrites == [read])
        #expect(await proto.satelliteModeActive == (state == 0x01))
    }

    /// A refused or garbled read leaves satellite mode off and connects.
    @Test func ic9100UnreadableSatelliteModeIsOff() async throws {
        let (proto, handler, mock, frame) = try await make(.Icom.ic9100())
        #expect(await proto.satelliteModeActive == false)
        #expect(try await run("V VFOB", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame([0x07, 0x01])])
    }

    @Test(arguments: [("V VFOA", UInt8(0xD0)), ("V Main", 0xD0), ("V VFOB", 0xD1), ("V Sub", 0xD1)])
    func ic9100InSatelliteModeSelectsBands(command: (String, UInt8)) async throws {
        let (_, handler, mock, frame) = try await make(.Icom.ic9100(), satelliteMode: 0x01)
        #expect(try await run(command.0, handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame([0x07, command.1])])
    }

    @Test(arguments: ["V MainA", "V MainB", "V SubA", "V SubB"])
    func ic9100InSatelliteModeRefusesBandAB(line: String) async throws {
        let (_, handler, mock, _) = try await make(.Icom.ic9100(), satelliteMode: 0x01)
        #expect(try await run(line, handler).returnCode == .invalidParam)
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// `f VFOB`: the Sub band, then Main again.
    @Test func ic9100InSatelliteModeReadsSub() async throws {
        let (_, handler, mock, frame) = try await make(.Icom.ic9100(), satelliteMode: 0x01)
        await mock.setResponse(for: frame([0x03]),
                               response: Data([0xFE, 0xFE, 0xE0, 0x7C, 0x03, 0x00, 0x00, 0x00, 0x35, 0x04, 0xFD]))
        let response = try await run("f VFOB", handler)
        #expect(response.formatDefault() == "435000000\n")
        #expect(await mock.recordedWrites == [frame([0x07, 0xD1]), frame([0x03]), frame([0x07, 0xD0])])
    }

    /// Setting satellite mode switches the selects; clearing it switches back.
    @Test func ic9100SatelliteModeFollowsSetFunction() async throws {
        let (proto, _, mock, frame) = try await make(.Icom.ic9100())
        try await proto.setFunction(.satelliteMode, enabled: true)
        try await proto.selectVFO(.b)
        try await proto.setFunction(.satelliteMode, enabled: false)
        try await proto.selectVFO(.b)
        #expect(await mock.recordedWrites == [
            frame([0x16, 0x5A, 0x01]), frame([0x07, 0xD1]), frame([0x16, 0x5A, 0x00]), frame([0x07, 0x01]),
        ])
    }

    /// A read updates it too (`icom_get_func`, `icom.c:7832-7856`).
    @Test func ic9100SatelliteModeFollowsGetFunction() async throws {
        let (proto, _, mock, frame) = try await make(.Icom.ic9100())
        await mock.setResponse(for: frame([0x16, 0x5A]),
                               response: Data([0xFE, 0xFE, 0xE0, 0x7C, 0x16, 0x5A, 0x01, 0xFD]))
        #expect(try await proto.getFunction(.satelliteMode))
        #expect(await proto.satelliteModeActive)
    }

    /// IC-910H: `1A 07 01`, then still `07 01`, as Hamlib.
    @Test func ic910HKeepsABSelectsInSatelliteMode() async throws {
        let (proto, _, mock, frame) = try await make(.Icom.ic910H())
        try await proto.setFunction(.satelliteMode, enabled: true)
        try await proto.selectVFO(.b)
        #expect(await mock.recordedWrites == [frame([0x1A, 0x07, 0x01]), frame([0x07, 0x01])])
    }

    // MARK: - `I`, `X`, `s`, `v` (RigctldCommandHandler+SatelliteSplitWrites)

    /// `I` / `X` fail in satellite mode with nothing sent. Hamlib sends
    /// `16 5A`, `0F 01`, then `ic9700_set_vfo` refuses `otherVFO`
    /// (`RPRT -1`); until 2026-12-26 we wrote the Sub band.
    @Test(arguments: [RadioDefinition.Icom.ic9100(), .Icom.ic9700()], ["I 435200000", "X USB 0"])
    func splitWritesFailInSatelliteMode(radio: RadioDefinition, line: String) async throws {
        let (_, handler, mock, _) = try await make(radio, satelliteMode: 0x01)
        #expect(try await run(line, handler).returnCode == .invalidParam)
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// Outside satellite mode `I` writes as before.
    @Test func ic9100SplitFrequencyOutsideSatelliteModeWrites() async throws {
        let (_, handler, mock, frame) = try await make(.Icom.ic9100(), satelliteMode: 0x00)
        await mock.setResponse(for: frame([0x0F]), response: Data([0xFE, 0xFE, 0xE0, 0x7C, 0x0F, 0x01, 0xFD]))
        #expect(try await run("I 435200000", handler).returnCode == .ok)
        #expect(await mock.recordedWrites.contains(frame([0x05, 0x00, 0x00, 0x20, 0x35, 0x04])))
    }

    /// `s` reports TX Sub in satellite mode (`icom.c:5934-5965`), after `0F`
    /// and a `16 5A` read; measured `0 Sub`.
    @Test(arguments: [RadioDefinition.Icom.ic9100(), .Icom.ic9700()])
    func getSplitReportsSubInSatelliteMode(radio: RadioDefinition) async throws {
        let (proto, handler, mock, frame) = try await make(radio, satelliteMode: 0x01)
        let address = await proto.civAddress
        await mock.setResponse(for: frame([0x0F]), response: Data([0xFE, 0xFE, 0xE0, address, 0x0F, 0x00, 0xFD]))
        await mock.setResponse(for: frame([0x16, 0x5A]),
                               response: Data([0xFE, 0xFE, 0xE0, address, 0x16, 0x5A, 0x01, 0xFD]))
        #expect(try await run("s", handler).formatDefault() == "0\nSub\n")
        #expect(await mock.recordedWrites == [frame([0x0F]), frame([0x16, 0x5A])])
    }

    /// `v`: `RPRT -11` on the IC-9100 / IC-910H, which have no `get_vfo`
    /// (`rig.c:4270-4276`). The IC-9700 keeps its answer.
    @Test(arguments: [RadioDefinition.Icom.ic9100(), .Icom.ic910H()])
    func getVFOIsNotAvailable(radio: RadioDefinition) async throws {
        let (_, handler, mock, _) = try await make(radio)
        #expect(try await run("v", handler).returnCode == .notSupported)
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func ic9700GetVFOIsUnchanged() async throws {
        let (_, handler, _, _) = try await make(.Icom.ic9700())
        #expect(try await run("v", handler).formatDefault() == "VFOA\n")
    }
}
