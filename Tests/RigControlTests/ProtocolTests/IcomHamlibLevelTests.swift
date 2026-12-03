import Foundation
import Testing
@testable import RigControl

/// Icom Hamlib-unit levels (icom_set_level / icom_get_level). Frames match
/// Hamlib 49d0aeb's output for 12 models captured with hamlib-set-matrix.py.
@Suite struct IcomHamlibLevelTests {

    private func make(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = await proto.transport as! MockSerialTransport
        await mock.reset()
        return (rig, mock, await proto.civAddress)
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }
    private func ack(_ address: UInt8) -> Data { reply(address, [0xFB]) }

    @Test(arguments: [
        (HamlibLevel.pbtInner, 0.5, [UInt8]([0x14, 0x07, 0x01, 0x27])),
        (.pbtOuter, 0.5, [0x14, 0x08, 0x01, 0x27]),
        (.notchRaw, 0.5, [0x14, 0x0D, 0x01, 0x27]),
        (.antiVOX, 0.5, [0x14, 0x17, 0x01, 0x27]),
        (.breakInDelay, 10, [0x14, 0x0F, 0x00, 0x10]),
        (.voxDelay, 5, [0x1A, 0x05, 0x01, 0x91, 0x05]),
        (.usbAF, 0.5, [0x1A, 0x05, 0x00, 0x60, 0x01, 0x27]),
    ])
    func ic7300WritesHamlibFrames(level: HamlibLevel, value: Double, body: [UInt8]) async throws {
        let (rig, mock, address) = try await make(.Icom.ic7300())
        await mock.setResponse(for: frame(address, body), response: ack(address))
        try await rig.setLevel(level, value: value)
        #expect(await mock.recordedWrites == [frame(address, body)])
    }

    @Test func agcTimeUsesTheModeTable() async throws {
        let (rig, mock, address) = try await make(.Icom.ic7300())
        // USB: 1.0 s -> index 5 (0.8 s is the largest time <= 1.0).
        await mock.setResponse(for: frame(address, [0x04]), response: reply(address, [0x04, 0x01, 0x01]))
        await mock.setResponse(for: frame(address, [0x1A, 0x04, 0x05]), response: ack(address))
        try await rig.setLevel(.agcTime, value: 1.0)
        #expect(await mock.recordedWrites.last == frame(address, [0x1A, 0x04, 0x05]))
        // AM: index 5 reads back as 1.6 s (agc_level2).
        await mock.reset()
        await mock.setResponse(for: frame(address, [0x04]), response: reply(address, [0x04, 0x02, 0x01]))
        await mock.setResponse(for: frame(address, [0x1A, 0x04]), response: reply(address, [0x1A, 0x04, 0x05]))
        #expect(try await rig.level(.agcTime) == 1.6)
    }

    @Test func normalizedLevelsReadBackOver255() async throws {
        let (rig, mock, address) = try await make(.Icom.ic7600())
        await mock.setResponse(for: frame(address, [0x14, 0x07]), response: reply(address, [0x14, 0x07, 0x02, 0x55]))
        #expect(try await rig.level(.pbtInner) == 1.0)
        await mock.setResponse(for: frame(address, [0x14, 0x0F]), response: reply(address, [0x14, 0x0F, 0x00, 0x42]))
        #expect(try await rig.level(.breakInDelay) == 42)
    }

    @Test func modelsWithoutTheLevelRejectBeforeIO() async throws {
        // Hamlib's IC-705 backend declares no AGC_TIME.
        let (rig, mock, _) = try await make(.Icom.ic705())
        await #expect(throws: RigError.self) { try await rig.setLevel(.agcTime, value: 1) }
        #expect(await mock.recordedWrites.isEmpty)
        #expect(!(await rig.writableHamlibLevels.contains(.agcTime)))
    }

    @Test func outOfRangeValuesRejectBeforeIO() async throws {
        let (rig, mock, _) = try await make(.Icom.ic7300())
        await #expect(throws: RigError.self) { try await rig.setLevel(.pbtInner, value: 1.5) }
        await #expect(throws: RigError.self) { try await rig.setLevel(.breakInDelay, value: 10_000) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// icom_set_level sends integer levels unscaled as 4-digit BCD
    /// (Hamlib 49d0aeb: `L BKINDL 1515` writes `14 0F 15 15`).
    @Test func breakInDelayIsUnscaledFourDigitBCD() async throws {
        let (rig, mock, address) = try await make(.Icom.ic7300())
        await mock.setResponse(for: Data([0xFE, 0xFE, address, 0xE0, 0x14, 0x0F, 0x15, 0x15, 0xFD]),
                               response: Data([0xFE, 0xFE, 0xE0, address, 0xFB, 0xFD]))
        try await rig.setLevel(.breakInDelay, value: 1515)
        #expect(await mock.recordedWrites.last == Data([0xFE, 0xFE, address, 0xE0, 0x14, 0x0F, 0x15, 0x15, 0xFD]))
    }

    /// Hamlib names RIG_LEVEL_BALANCE `BAL` (misc.c); IC-7600 declares it.
    @Test func balanceUsesHamlibName() async throws {
        #expect(HamlibLevel(rawValue: "BAL") == .balance)
        let rig = try RigController(radio: .Icom.ic7600(), connection: .mock)
        #expect(await rig.writableHamlibLevels.contains(.balance))
    }

    @Test func bridgeSpeaksHamlibUnits() async throws {
        let (rig, mock, address) = try await make(.Icom.ic7300())
        await mock.setResponse(for: frame(address, [0x14, 0x0F, 0x00, 0x10]), response: ack(address))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setLevel(name: "BKINDL", value: "10")).returnCode == .ok)
        await mock.setResponse(for: frame(address, [0x14, 0x07]), response: reply(address, [0x14, 0x07, 0x01, 0x27]))
        #expect(await handler.handle(.getLevel(name: "PBT_IN")).data == ["0.498039"])
        // The model's dump_state set mask now carries BKINDL (bit 18).
        #expect(await handler.hamlibLevelMasks().set & (1 << 18) != 0)
    }
    @Test func rejectsNonFiniteAndUnrepresentableLevelValues() async throws {
        let rig = try RigController(radio: .Icom.ic7300(), connection: .mock)
        try await rig.connect()
        for value in [Double.nan, .infinity, -.infinity, Double.greatestFiniteMagnitude] {
            await #expect(throws: RigError.self) { try await rig.setLevel(.breakInDelay, value: value) }
        }
    }

    /// ic910_set_level: VOXDELAY through S_MEM_VOXDELAY, `1A 03` + BCD.
    @Test func ic910VOXDelayUsesMemorySubcommand() async throws {
        let (rig, mock, address) = try await make(.Icom.ic910H())
        let frame = Data([0xFE, 0xFE, address, 0xE0, 0x1A, 0x03, 0x05, 0xFD])
        await mock.setResponse(for: frame, response: Data([0xFE, 0xFE, 0xE0, address, 0xFB, 0xFD]))
        try await rig.setLevel(.voxDelay, value: 5)
        #expect(await mock.recordedWrites.last == frame)
    }
}
