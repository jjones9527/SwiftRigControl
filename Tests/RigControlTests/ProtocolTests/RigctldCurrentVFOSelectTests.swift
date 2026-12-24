import Foundation
import Testing
@testable import RigControl

/// A rigctld request with no VFO token is Hamlib's `RIG_VFO_CURR`: on an
/// Icom without `0x25` it is a plain `03` / `04` / `05` / `06`, with no
/// `07` select before or after (`rig.c:3300-3314`, `icom.c:10142-10148`,
/// Hamlib `ba5c3640c`). Through v1.6.0 the bridge sent `07 00` (IC-7100) or
/// `07 D0` (IC-7600) first, so a `rigctl -m 2` client opening (it reads the
/// frequency) moved an operator on VFO B / Sub back to A / Main.
@Suite struct RigctldCurrentVFOSelectTests {

    private let parser = RigctldCommandParser()

    private func make(_ radio: RadioDefinition) async throws
        -> (RigController, RigctldCommandHandler, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        return (rig, RigctldCommandHandler(rigController: rig), mock, await proto.civAddress)
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: parser))
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }

    /// 14.074 MHz in CI-V BCD.
    private let hz14074: [UInt8] = [0x00, 0x40, 0x07, 0x14, 0x00]

    @Test(arguments: [RadioDefinition.Icom.ic7100(), .Icom.ic7600()])
    func untargetedFrequencyReadSendsOnlyTheRead(radio: RadioDefinition) async throws {
        let (_, handler, mock, address) = try await make(radio)
        await mock.setResponse(for: frame(address, [0x03]), response: reply(address, [0x03] + hz14074))

        #expect(try await run("f", handler).data == ["14074000"])
        #expect(await mock.recordedWrites == [frame(address, [0x03])])
    }

    @Test func currVFOTokenIsTheSameAsNoToken() async throws {
        let (_, handler, mock, address) = try await make(.Icom.ic7100())
        await mock.setResponse(for: frame(address, [0x03]), response: reply(address, [0x03] + hz14074))

        #expect(try await run("f currVFO", handler).data == ["14074000"])
        #expect(await mock.recordedWrites == [frame(address, [0x03])])
    }

    @Test func untargetedFrequencyWriteSendsOnlyTheWrite() async throws {
        let (_, handler, mock, address) = try await make(.Icom.ic7100())

        #expect(try await run("F 14074000", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame(address, [0x05] + hz14074)])
    }

    /// An operator on Sub stays on Sub: after `V Sub` the untargeted read
    /// is `03` alone, not `07 D0` + `03` + `07 D1`.
    @Test func ic7600OnSubReadsSubWithoutSelecting() async throws {
        let (_, handler, mock, address) = try await make(.Icom.ic7600())
        await mock.setResponse(for: frame(address, [0x03]), response: reply(address, [0x03] + hz14074))

        #expect(try await run("V Sub", handler).returnCode == .ok)
        #expect(try await run("f", handler).data == ["14074000"])
        #expect(await mock.recordedWrites == [frame(address, [0x07, 0xD1]), frame(address, [0x03])])
    }

    @Test func ic7100OnVFOBWritesVFOBWithoutSelecting() async throws {
        let (_, handler, mock, address) = try await make(.Icom.ic7100())

        #expect(try await run("V VFOB", handler).returnCode == .ok)
        #expect(try await run("F 14074000", handler).returnCode == .ok)
        #expect(await mock.recordedWrites == [frame(address, [0x07, 0x01]), frame(address, [0x05] + hz14074)])
    }

    @Test(arguments: [RadioDefinition.Icom.ic7100(), .Icom.ic7600()])
    func untargetedModeReadAndWriteSendNoSelect(radio: RadioDefinition) async throws {
        let (_, handler, mock, address) = try await make(radio)
        await mock.setResponse(for: frame(address, [0x04]), response: reply(address, [0x04, 0x01, 0x01]))
        await mock.setResponse(for: frame(address, [0x1A, 0x06]), response: reply(address, [0x1A, 0x06, 0x00, 0x00]))

        #expect(try await run("m", handler).data.first == "USB")
        #expect(try await run("M USB 0", handler).returnCode == .ok)
        let writes = await mock.recordedWrites
        #expect(!writes.isEmpty)
        #expect(writes.allSatisfy { $0[4] != 0x07 })
    }

    /// An explicit token for another VFO still selects it and selects the
    /// current one again (IcomCIVProtocol+VFORestore).
    @Test func explicitOtherVFOStillSelectsAndRestores() async throws {
        let (_, handler, mock, address) = try await make(.Icom.ic7100())
        await mock.setResponse(for: frame(address, [0x03]), response: reply(address, [0x03] + hz14074))

        #expect(try await run("f VFOB", handler).data == ["14074000"])
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0x01]), frame(address, [0x03]), frame(address, [0x07, 0x00]),
        ])
    }

    /// Divergence kept: an explicit token naming the current VFO still sends
    /// the select (Hamlib skips it, `icom.c:10177-10179`), as library calls do.
    @Test func explicitCurrentVFOKeepsTheSelect() async throws {
        let (_, handler, mock, address) = try await make(.Icom.ic7100())
        await mock.setResponse(for: frame(address, [0x03]), response: reply(address, [0x03] + hz14074))

        #expect(try await run("f VFOA", handler).data == ["14074000"])
        #expect(await mock.recordedWrites == [frame(address, [0x07, 0x00]), frame(address, [0x03])])
    }

    /// The library default is an explicit VFO A and is unchanged.
    @Test func libraryDefaultStillSelectsVFOA() async throws {
        let (rig, _, mock, address) = try await make(.Icom.ic7100())
        await mock.setResponse(for: frame(address, [0x03]), response: reply(address, [0x03] + hz14074))

        #expect(try await rig.frequency(cached: false) == 14_074_000)
        #expect(await mock.recordedWrites == [frame(address, [0x07, 0x00]), frame(address, [0x03])])
    }
}

/// The same over a real socket, as `rigctl -m 2` sends it.
@Suite(.serialized) struct RigctldCurrentVFOSelectSocketTests {

    @Test func frequencyReadOverTheSocketSendsNoSelect() async throws {
        let rig = try RigController(radio: .Icom.ic7600(), connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let read = Data([0xFE, 0xFE, 0x7A, 0xE0, 0x03, 0xFD])
        await mock.setResponse(for: read, response: Data([0xFE, 0xFE, 0xE0, 0x7A, 0x03,
                                                          0x00, 0x40, 0x07, 0x14, 0x00, 0xFD]))
        let server = RigControlServer(rigController: rig)
        let port = try await startOnFreePort(server)
        defer { Task { await server.stop() } }
        let client = try await TestClient.connect(port: port)
        defer { client.close() }

        #expect(try await client.request("f", lines: 1) == "14074000\n")
        #expect(await mock.recordedWrites == [read])
    }
}
