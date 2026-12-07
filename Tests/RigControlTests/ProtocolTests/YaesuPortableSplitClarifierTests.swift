import Foundation
import Testing
@testable import RigControl

/// FT-817/818/857/857D/897/897D split and clarifier, ported from Hamlib
/// `8fbfedd` ft817.c, ft857.c and ft897.c. The expected frames are the ones
/// `rigctl` wrote for the same command in the refused-row audit
/// (`HAMLIB_REFUSED_ROWS_2026-12-07.json`). Mock-tested only.
@Suite struct YaesuPortableSplitClarifierTests {

    static let family: [RadioDefinition] = [.Yaesu.ft817, .Yaesu.ft818, .Yaesu.ft857, .Yaesu.ft857D, .Yaesu.ft897, .Yaesu.ft897D]

    private func make(_ base: RadioDefinition) async throws -> (RigctldCommandHandler, MockTransport, YaesuPortableCAT) {
        let mock = MockTransport()
        let radio = try #require(base.createProtocol(transport: mock) as? YaesuPortableCAT)
        let definition = RadioDefinition(manufacturer: .yaesu, model: base.model, defaultBaudRate: base.defaultBaudRate,
                                         capabilities: base.capabilities, protocolFactory: { _ in radio })
        let rig = try RigController(radio: definition, connection: .mock)
        try await rig.connect()
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock, radio)
    }

    private func acked(_ mock: MockTransport, _ frames: [[UInt8]]) async {
        for frame in frames { await mock.setResponse(for: Data(frame), response: Data([0])) }
    }

    /// `J 100` → `00 00 00 10 F5` on every model: the offset alone.
    @Test(arguments: family)
    func setRITWritesTheOffsetOnly(radio: RadioDefinition) async throws {
        let (handler, mock, _) = try await make(radio)
        let frames: [[UInt8]] = [[0, 0, 0, 0x10, 0xF5], [0xFF, 0, 0, 0x12, 0xF5], [0, 0, 0, 0, 0xF5]]
        await acked(mock, frames)
        #expect(await handler.handle(.setRIT(hz: 100)).returnCode == .ok)
        #expect(await handler.handle(.setRIT(hz: -120)).returnCode == .ok)
        #expect(await handler.handle(.setRIT(hz: 0)).returnCode == .ok)
        #expect(await mock.recordedWrites == frames.map { Data($0) })
        #expect(await handler.handle(.setRIT(hz: 10_000)).returnCode != .ok)
    }

    /// `U RIT 1` → `00 00 00 00 05`; the FT-897D has no RIG_FUNC_RIT.
    @Test(arguments: family)
    func ritFunctionSwitchesTheClarifier(radio: RadioDefinition) async throws {
        let (handler, mock, _) = try await make(radio)
        await acked(mock, [[0, 0, 0, 0, 0x05], [0, 0, 0, 0, 0x85]])
        let on = await handler.handle(.setFunc(name: "RIT", enabled: true))
        let off = await handler.handle(.setFunc(name: "RIT", enabled: false))
        if radio.model == "FT-897D" {
            #expect(on.returnCode != .ok && off.returnCode != .ok)
            #expect(await mock.recordedWrites.isEmpty)
        } else {
            #expect(on.returnCode == .ok && off.returnCode == .ok)
            #expect(await mock.recordedWrites == [Data([0, 0, 0, 0, 0x05]), Data([0, 0, 0, 0, 0x85])])
        }
        // has_get_func is NONE: no readback, no I/O.
        await mock.reset()
        #expect(await handler.handle(.getFunc(name: "RIT")).returnCode != .ok)
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// `S 1 VFOB` → `00 00 00 00 02` (the backend's frame; for the FT-857
    /// family `rigctl`'s frontend also toggled and read the VFO first).
    @Test(arguments: family)
    func splitWritesSplitOnAndOff(radio: RadioDefinition) async throws {
        let (handler, mock, _) = try await make(radio)
        await acked(mock, [[0, 0, 0, 0, 0x02], [0, 0, 0, 0, 0x82]])
        #expect(await handler.handle(.setSplitVFO(enabled: true, txVFO: "VFOB")).returnCode == .ok)
        #expect(await handler.handle(.setSplitVFO(enabled: false, txVFO: "VFOA")).returnCode == .ok)
        #expect(await mock.recordedWrites == [Data([0, 0, 0, 0, 0x02]), Data([0, 0, 0, 0, 0x82])])
    }

    /// `I 14075000` on the FT-897 → split on, toggle, set, toggle back.
    @Test func splitFrequencyTogglesLikeRigctl() async throws {
        let (handler, mock, _) = try await make(.Yaesu.ft897)
        let frames: [[UInt8]] = [[0, 0, 0, 0, 0x02], [0, 0, 0, 0, 0x81], [0x01, 0x40, 0x75, 0x00, 0x01], [0, 0, 0, 0, 0x81]]
        await acked(mock, frames)
        #expect(await handler.handle(.setSplitFrequency(hz: 14_075_000)).returnCode == .ok)
        #expect(await mock.recordedWrites == frames.map { Data($0) })
    }

    /// In receive the split bit comes from EEPROM: 0x7A on the FT-817/818,
    /// 0x8D (read as the word at 0x8C) on the FT-857/897.
    @Test(arguments: [
        (RadioDefinition.Yaesu.ft817, [UInt8(0x00), 0x7A], [UInt8(0x80), 0x00]),
        (.Yaesu.ft818, [0x00, 0x7A], [0x80, 0x00]),
        (.Yaesu.ft857D, [0x00, 0x8C], [0x00, 0x80]),
        (.Yaesu.ft897, [0x00, 0x8C], [0x00, 0x80]),
    ])
    func splitReadInReceiveUsesEEPROM(radio: RadioDefinition, address: [UInt8], reply: [UInt8]) async throws {
        let (handler, mock, portable) = try await make(radio)
        await mock.setResponse(for: Data([0, 0, 0, 0, 0xF7]), response: Data([0xFF]))
        let read = Data(address + [0, 0, 0xBB])
        await mock.setResponse(for: read, response: Data(reply))
        #expect(try await portable.getSplit())
        #expect(await mock.recordedWrites == [Data([0, 0, 0, 0, 0xF7]), read])
        await mock.setResponse(for: read, response: Data([0, 0]))
        #expect(await handler.handle(.getSplitVFO).data.first == "0")
    }

    /// While transmitting, TX status bit 5 is split and no EEPROM is read.
    @Test func splitReadWhileTransmittingUsesTXStatus() async throws {
        let (_, mock, portable) = try await make(.Yaesu.ft857)
        await mock.setResponse(for: Data([0, 0, 0, 0, 0xF7]), response: Data([0x20]))
        #expect(try await portable.getSplit())
        #expect(await mock.recordedWrites == [Data([0, 0, 0, 0, 0xF7])])
    }

    /// The public API switches and sets in one call; the FT-897D writes only
    /// the offset.
    @Test func publicSetRITSwitchesThenWritesTheOffset() async throws {
        let (_, mock, portable) = try await make(.Yaesu.ft857D)
        await acked(mock, [[0, 0, 0, 0, 0x05], [0xFF, 0, 0, 0x05, 0xF5], [0, 0, 0, 0, 0x85]])
        try await portable.setRIT(RITXITState(enabled: true, offset: -50))
        try await portable.setRIT(.disabled)
        #expect(await mock.recordedWrites == [Data([0, 0, 0, 0, 0x05]), Data([0xFF, 0, 0, 0x05, 0xF5]), Data([0, 0, 0, 0, 0x85])])

        let (_, mock897D, portable897D) = try await make(.Yaesu.ft897D)
        await acked(mock897D, [[0, 0, 0, 0x05, 0xF5], [0, 0, 0, 0, 0xF5]])
        try await portable897D.setRIT(RITXITState(enabled: true, offset: 50))
        try await portable897D.setRIT(.disabled)
        #expect(await mock897D.recordedWrites == [Data([0, 0, 0, 0x05, 0xF5]), Data([0, 0, 0, 0, 0xF5])])
    }
}
