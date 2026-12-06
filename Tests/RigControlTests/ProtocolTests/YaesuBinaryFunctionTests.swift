import Foundation
import Testing
@testable import RigControl

/// Write-only function toggles on the binary Yaesus. Opcodes from Hamlib
/// 49d0aeb ft817.c:180-207 (same in ft857.c and ft897.c) and ft847.c:282-290.
@Suite struct YaesuBinaryFunctionTests {

    @Test func portableLockAndToneOpcodesDrainTheirAck() async throws {
        let mock = MockTransport()
        let radio = YaesuPortableCAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        let frames: [Data] = [
            Data([0, 0, 0, 0, 0x00]), Data([0, 0, 0, 0, 0x80]),
            Data([0x4A, 0, 0, 0, 0x0A]), Data([0x2A, 0, 0, 0, 0x0A]), Data([0x8A, 0, 0, 0, 0x0A]),
        ]
        for frame in frames { await mock.setResponse(for: frame, response: Data([0])) }
        try await radio.setFunction(.lock, enabled: true)
        try await radio.setFunction(.lock, enabled: false)
        try await radio.setFunction(.ctcssTone, enabled: true)
        try await radio.setFunction(.ctcssSquelch, enabled: true)
        try await radio.setFunction(.ctcssSquelch, enabled: false)
        #expect(await mock.recordedWrites == frames)
    }

    @Test func portableDCSIsWriteOnly() async throws {
        let mock = MockTransport()
        let radio = YaesuPortableCAT(transport: mock, capabilities: .full)
        try await radio.connect()
        let on = Data([0x0A, 0, 0, 0, 0x0A])
        let off = Data([0x8A, 0, 0, 0, 0x0A])
        await mock.setResponse(for: on, response: Data([0]))
        await mock.setResponse(for: off, response: Data([0]))
        try await radio.setFunction(.dcsSquelch, enabled: true)
        try await radio.setFunction(.dcsSquelch, enabled: false)
        #expect(await mock.recordedWrites.suffix(2) == [on, off])
        let rig = try RigController(radio: .Yaesu.ft817, connection: .mock)
        try await rig.connect()
        let masks = await RigctldCommandHandler(rigController: rig).hamlibFunctionMasks()
        #expect(masks.set & (UInt64(1) << 33) != 0 && masks.get & (UInt64(1) << 33) == 0)
    }

    @Test func portableFunctionsHaveNoReadback() async throws {
        let mock = MockTransport()
        let radio = YaesuPortableCAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        await #expect(throws: RigError.self) { _ = try await radio.getFunction(.lock) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func ft847ToneToggleIsUnacknowledged() async throws {
        let mock = MockTransport()
        let radio = YaesuFT847CAT(transport: mock, capabilities: .full)
        try await radio.connect()
        await mock.reset()
        try await radio.setFunction(.ctcssTone, enabled: true)
        try await radio.setFunction(.ctcssSquelch, enabled: true)
        try await radio.setFunction(.ctcssTone, enabled: false)
        #expect(await mock.recordedWrites == [
            Data([0x4A, 0, 0, 0, 0x0A]), Data([0x2A, 0, 0, 0, 0x0A]), Data([0x8A, 0, 0, 0, 0x0A]),
        ])
        await #expect(throws: RigError.self) { try await radio.setFunction(.lock, enabled: true) }
    }

    /// Hamlib reports these functions in has_set_func only.
    @Test func bridgeLeavesWriteOnlyFunctionsOutOfTheGetMask() async throws {
        let rig = try RigController(radio: .Yaesu.ft817, connection: .mock)
        try await rig.connect()
        let masks = await RigctldCommandHandler(rigController: rig).hamlibFunctionMasks()
        let bits: UInt64 = (1 << 4) | (1 << 5) | (1 << 16)   // TONE, TSQL, LOCK
        #expect(masks.set & bits == bits)
        #expect(masks.get & bits == 0)
    }
}

/// TOGGLE is the only VFO operation Hamlib declares for the FT-817/857/897
/// families (ft817.c:1973, ft857.c:1650, ft897.c:1199).
@Suite struct YaesuPortableVFOOperationTests {

    @Test(arguments: [RadioDefinition.Yaesu.ft817, .Yaesu.ft818, .Yaesu.ft857, .Yaesu.ft857D, .Yaesu.ft897, .Yaesu.ft897D])
    func toggleSendsOpcode81(radio: RadioDefinition) async throws {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data([0, 0, 0, 0, 0x81]), response: Data([0]))
        try await rig.performVFOOperation(.toggle)
        #expect(await mock.recordedWrites == [Data([0, 0, 0, 0, 0x81])], "\(radio.fullName)")
        await #expect(throws: RigError.self) { try await rig.performVFOOperation(.exchange) }
        #expect(await mock.recordedWrites.count == 1)
    }
}
