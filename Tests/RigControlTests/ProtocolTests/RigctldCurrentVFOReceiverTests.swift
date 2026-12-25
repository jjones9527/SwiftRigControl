import Foundation
import Testing
@testable import RigControl

/// Bridge commands Hamlib runs on `RIG_VFO_CURR` read the current VFO, not
/// a hard-coded VFO A (Hamlib `ba5c3640c`): `get_dcd` is `ARG_NOVFO`
/// (rigctl_parse.c:442) so `rig_get_dcd` always gets `RIG_VFO_CURR`
/// (`rig.c:5034-5040`); `send_morse` checks the mode of `RIG_VFO_CURR`
/// (`rig.c:8335`); a receiver setting without a token is `RIG_VFO_CURR`.
/// Through v1.6.0 the bridge passed `.a`: on an Icom on VFO B / Sub that
/// is `07 00` + read + `07 01`, on a TH-D72 band B it read band A.
@Suite struct RigctldCurrentVFOReceiverTests {

    private let parser = RigctldCommandParser()

    private func makeIcom(_ radio: RadioDefinition) async throws
        -> (RigctldCommandHandler, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock, await proto.civAddress)
    }

    private func makeText(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: parser))
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }
    private func text(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: get_dcd

    @Test func ic7100OnVFOBReadsDCDWithoutSelectingA() async throws {
        let (handler, mock, address) = try await makeIcom(.Icom.ic7100())
        await mock.setResponse(for: frame(address, [0x15, 0x01]), response: reply(address, [0x15, 0x01, 0x01]))

        #expect(try await run("V VFOB", handler).returnCode == .ok)
        let response = try await run("\\get_dcd", handler)
        #expect(response.formatDefault() == "1\n")
        #expect(await mock.recordedWrites == [frame(address, [0x07, 0x01]), frame(address, [0x15, 0x01])])
    }

    @Test func ic7600OnMainSendsOnlyTheDCDRead() async throws {
        let (handler, mock, address) = try await makeIcom(.Icom.ic7600())
        await mock.setResponse(for: frame(address, [0x15, 0x01]), response: reply(address, [0x15, 0x01, 0x00]))

        let response = try await run("+\\get_dcd", handler)
        #expect(response.formatExtended() == "get_dcd:\nDCD: 0\nRPRT 0\n")
        #expect(await mock.recordedWrites == [frame(address, [0x15, 0x01])])
    }

    /// netrigctl appends `VFOA` in vfo mode whatever the current VFO
    /// (netrigctl.c:1464); rigctld ignores it (ARG_NOVFO), so do we.
    @Test func netrigctlVFOATokenStillReadsTheCurrentVFO() async throws {
        let (handler, mock, address) = try await makeIcom(.Icom.ic7600())
        await mock.setResponse(for: frame(address, [0x15, 0x01]), response: reply(address, [0x15, 0x01, 0x01]))

        #expect(try await run("V Sub", handler).returnCode == .ok)
        #expect(try await run("\\get_dcd VFOA", handler).formatDefault() == "1\n")
        #expect(await mock.recordedWrites == [frame(address, [0x07, 0xD1]), frame(address, [0x15, 0x01])])
    }

    /// TH handhelds read the current band (`th.c:1818-1826`).
    @Test func thd72OnBandBReadsBandB() async throws {
        let (handler, mock) = try await makeText(.Kenwood.thd72A)
        func cr(_ s: String) -> Data { Data((s + "\r").utf8) }
        await mock.setResponse(for: cr("BC 1"), response: cr("BC 1"))
        await mock.setResponse(for: cr("BY 1"), response: cr("BY 1,1"))

        #expect(try await run("V VFOB", handler).returnCode == .ok)
        #expect(try await run("\\get_dcd", handler).formatDefault() == "1\n")
        #expect(await text(mock).suffix(1) == ["BY 1\r"])
    }

    /// Kenwood HF reads `BY` for `RIG_VFO_CURR` whatever the VFO
    /// (`kenwood.c:5889-5906`); VFO B must not turn that into a refusal.
    @Test func ts480OnVFOBStillReadsBY() async throws {
        let (handler, mock) = try await makeText(.Kenwood.ts480SAT)
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID020;".utf8))
        await mock.setResponse(for: Data("BY;".utf8), response: Data("BY10;".utf8))

        #expect(try await run("V VFOB", handler).returnCode == .ok)
        #expect(try await run("\\get_dcd", handler).formatDefault() == "1\n")
        #expect(await text(mock).last == "BY;")
    }

    // MARK: send_morse mode check

    @Test func sendMorseChecksTheCurrentVFOMode() async throws {
        let (handler, mock, address) = try await makeIcom(.Icom.ic7100())
        await mock.setResponse(for: frame(address, [0x04]), response: reply(address, [0x04, 0x03, 0x01]))

        #expect(try await run("V VFOB", handler).returnCode == .ok)
        #expect(try await run("b CQ", handler).returnCode == .ok)
        let writes = await mock.recordedWrites
        #expect(Array(writes.prefix(2)) == [frame(address, [0x07, 0x01]), frame(address, [0x04])])
        #expect(writes.dropFirst().allSatisfy { $0[4] != 0x07 })
    }

    // MARK: receiver settings

    @Test func untokenedReceiverSettingReadsTheCurrentVFO() async throws {
        let (handler, mock, address) = try await makeIcom(.Icom.ic7100())

        #expect(try await run("V VFOB", handler).returnCode == .ok)
        _ = try await run("\\get_ts", handler)
        let writes = await mock.recordedWrites
        #expect(writes.count == 2)
        #expect(writes.first == frame(address, [0x07, 0x01]))
        #expect(writes.dropFirst().allSatisfy { $0[4] != 0x07 })
    }

    @Test func currVFOTokenIsAcceptedForReceiverSettings() throws {
        let request = try RigctldRequest.parse("\\get_ts currVFO", parser: parser)
        #expect(request.command == .getReceiverSetting(.tuningStep, vfo: .a))
        #expect(request.vfo == "currVFO")
    }

    @Test func explicitVFOAStillSelectsAAndRestores() async throws {
        let (handler, mock, address) = try await makeIcom(.Icom.ic7100())

        #expect(try await run("V VFOB", handler).returnCode == .ok)
        _ = try await run("\\get_ts VFOA", handler)
        let writes = await mock.recordedWrites
        #expect(writes.first == frame(address, [0x07, 0x01]))
        #expect(writes.dropFirst().first == frame(address, [0x07, 0x00]))
        #expect(writes.last == frame(address, [0x07, 0x01]))
    }
}
