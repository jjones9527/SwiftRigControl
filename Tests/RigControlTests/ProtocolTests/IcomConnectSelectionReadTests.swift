import Foundation
import Testing
@testable import RigControl

/// `07 D2` at connect on the models where Hamlib registers `icom_get_vfo`
/// (IC-7600, IC-7610, IC-7760, IC-7800, IC-785x). Hamlib reads it in
/// `rig_open` (`rig.c:2180-2184`, Hamlib `ba5c3640c`), so an operator who
/// had Sub selected stays on Sub; a failed read does not fail the open.
@Suite struct IcomConnectSelectionReadTests {

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }

    /// 14.074 MHz in CI-V BCD.
    private let hz14074: [UInt8] = [0x00, 0x40, 0x07, 0x14, 0x00]

    private func make(_ radio: RadioDefinition) async throws -> (RigController, IcomCIVProtocol, MockTransport, UInt8) {
        let mock = MockTransport()
        let rig = try RigController(radio: radio, transport: mock)
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        return (rig, proto, mock, await proto.civAddress)
    }

    @Test(arguments: [
        RadioDefinition.Icom.ic7600(), .Icom.ic7610(), .Icom.ic7760(),
        .Icom.ic7800(), .Icom.ic7850(), .Icom.ic7851(),
    ])
    func getVFOModelsReadTheSelectionAtConnect(radio: RadioDefinition) async throws {
        let (rig, proto, mock, address) = try await make(radio)
        await mock.setResponse(for: frame(address, [0x07, 0xD2]), response: reply(address, [0x07, 0xD2, 0x01]))

        try await rig.connect()
        #expect(await mock.recordedWrites == [frame(address, [0x07, 0xD2])])
        #expect(await proto.currentVFO == .sub)
        #expect(await rig.lastSelectedVFO() == .sub)
    }

    // The IC-9100 and IC-9700 read satellite mode (`16 5A`) at connect:
    // IcomSatelliteModeTests, IC9700SatelliteModeTests.
    @Test(arguments: [RadioDefinition.Icom.ic7100(), .Icom.ic7300(), .Icom.ic910H()])
    func otherModelsSendNothingAtConnect(radio: RadioDefinition) async throws {
        let (rig, proto, mock, _) = try await make(radio)
        try await rig.connect()
        #expect(await mock.recordedWrites.isEmpty)
        #expect(await proto.currentVFO == .a)
    }

    @Test func mainReadingIsMain() async throws {
        let (rig, proto, mock, address) = try await make(.Icom.ic7600())
        await mock.setResponse(for: frame(address, [0x07, 0xD2]), response: reply(address, [0x07, 0xD2, 0x00]))
        try await rig.connect()
        #expect(await proto.currentVFO == .main)
    }

    /// The operator on Sub stays there: an untargeted rigctld read sends `03`
    /// alone, and a Main read selects Sub again afterwards.
    @Test func subAtConnectIsWhereLaterOperationsReturn() async throws {
        let (rig, _, mock, address) = try await make(.Icom.ic7600())
        await mock.setResponse(for: frame(address, [0x07, 0xD2]), response: reply(address, [0x07, 0xD2, 0x01]))
        await mock.setResponse(for: frame(address, [0x03]), response: reply(address, [0x03] + hz14074))
        try await rig.connect()
        await mock.reset()
        await mock.setResponse(for: frame(address, [0x03]), response: reply(address, [0x03] + hz14074))

        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.getFrequency).data == ["14074000"])
        #expect(await mock.recordedWrites == [frame(address, [0x03])])

        await mock.reset()
        await mock.setResponse(for: frame(address, [0x03]), response: reply(address, [0x03] + hz14074))
        #expect(try await rig.frequency(vfo: .main, cached: false) == 14_074_000)
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0xD0]), frame(address, [0x03]), frame(address, [0x07, 0xD1]),
        ])
    }

    /// NAK: `03`, then `07 D2` once more (`icom.c:3027-3045`); a second NAK
    /// keeps Main / VFO A and the connect succeeds.
    @Test func refusedReadFallsBackAndConnects() async throws {
        let (rig, proto, mock, address) = try await make(.Icom.ic7600())
        await mock.setResponse(for: frame(address, [0x07, 0xD2]), response: reply(address, [0xFA]))
        await mock.setResponse(for: frame(address, [0x03]), response: reply(address, [0x03] + hz14074))

        try await rig.connect()
        #expect(await rig.isConnected)
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0xD2]), frame(address, [0x03]), frame(address, [0x07, 0xD2]),
        ])
        #expect(await proto.currentVFO == .a)
        #expect(await proto.selectionReadAtConnect == nil)
    }

    /// A radio waking from standby refuses the first read and answers the retry.
    @Test func refusalThenAnswerUsesTheAnswer() async throws {
        let (rig, proto, mock, address) = try await make(.Icom.ic7760())
        await mock.setChunkedResponse([
            reply(address, [0xFA]), reply(address, [0x03] + hz14074), reply(address, [0x07, 0xD2, 0x01]),
        ])

        try await rig.connect()
        #expect(await mock.recordedWrites == [
            frame(address, [0x07, 0xD2]), frame(address, [0x03]), frame(address, [0x07, 0xD2]),
        ])
        #expect(await proto.currentVFO == .sub)
    }

    /// The `03` retry is refused too: no second `07 D2`.
    @Test func refusedFrequencyReadStopsTheRetry() async throws {
        let (rig, proto, mock, address) = try await make(.Icom.ic7800())
        await mock.setChunkedResponse([reply(address, [0xFA]), reply(address, [0xFA])])

        try await rig.connect()
        #expect(await mock.recordedWrites == [frame(address, [0x07, 0xD2]), frame(address, [0x03])])
        #expect(await proto.currentVFO == .a)
    }

    @Test func timeoutFallsBackAndConnects() async throws {
        let (rig, proto, mock, address) = try await make(.Icom.ic7610())
        await mock.setShouldThrowOnRead(true)

        try await rig.connect()
        #expect(await rig.isConnected)
        #expect(await mock.recordedWrites == [frame(address, [0x07, 0xD2])])
        #expect(await proto.currentVFO == .a)
        #expect(await rig.lastSelectedVFO() == .a)
    }

    @Test func malformedReplyFallsBackAndConnects() async throws {
        let (rig, proto, mock, address) = try await make(.Icom.ic7600())
        await mock.setResponse(for: frame(address, [0x07, 0xD2]), response: reply(address, [0x07, 0xD2, 0x05]))

        try await rig.connect()
        #expect(await rig.isConnected)
        #expect(await proto.currentVFO == .a)
    }
}
