import Foundation
import Testing
@testable import RigControl

/// `h currVFO 0` (get_channel of the current VFO) on the bench IC-7100 put
/// `0E D3` (scan resume on, a set) on the wire on 2026-12-25: the FUNC pass
/// read RESUME, and the read form of RESUME was the "on" command. Hamlib
/// cannot read RESUME on Icom (no case in icom_get_func, `icom.c:7807-7810`
/// at ba5c3640c) and its IC-7100 has_get_func omits it (`ic7100.c:242`).
@Suite struct IcomReadOnlyChannelReadTests {

    /// Answers the frequency read with 14.074 MHz and every other frame with
    /// a NAK (no echo), recording what was written. get_channel needs the
    /// frequency and goes on through every other field when reads fail.
    private actor NAKTransport: SerialTransport {
        let radio: UInt8
        private var queued: [Data] = []
        private var open = false
        private(set) var writes: [Data] = []

        init(radio: UInt8) { self.radio = radio }

        var isOpen: Bool { open }
        func open() async throws { open = true }
        func close() async { open = false }
        func flush() async throws { queued.removeAll() }
        func setDTR(_ enabled: Bool) async throws {}
        func setRTS(_ enabled: Bool) async throws {}
        func clearWrites() { writes.removeAll() }

        func write(_ data: Data) async throws {
            writes.append(data)
            if IcomReadOnlyChannelReadTests.body(data) == [0x03] {
                queued.append(Data([0xFE, 0xFE, 0xE0, radio, 0x03, 0x00, 0x40, 0x07, 0x14, 0x00, 0xFD]))
            } else {
                queued.append(Data([0xFE, 0xFE, 0xE0, radio, 0xFA, 0xFD]))
            }
        }

        func read(timeout: TimeInterval) async throws -> Data {
            if !queued.isEmpty { return queued.removeFirst() }
            throw RigError.timeout
        }

        func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
            try await read(timeout: timeout)
        }
    }

    /// The command bytes of a written CI-V frame.
    fileprivate static func body(_ frame: Data) -> [UInt8] { [UInt8](frame.dropFirst(4).dropLast()) }

    @Test(arguments: [RadioDefinition.Icom.ic7100(), .Icom.ic9100(), .Icom.ic910H()])
    func currentVFOChannelReadWritesNoScanCommand(_ radio: RadioDefinition) async throws {
        let address = try #require(radio.civAddress)
        let transport = NAKTransport(radio: address)
        let rig = try RigController(radio: radio, transport: transport)
        try await rig.connect()
        await transport.clearWrites()
        let handler = RigctldCommandHandler(rigController: rig)
        _ = await handler.handle(.getChannel(target: "currVFO", readOnly: 0))
        let writes = await transport.writes
        // It got past the frequency to the function pass (16 xx reads).
        #expect(writes.contains { Self.body($0).first == 0x16 })
        // 0E is the scan command family; every sub-command is an action.
        #expect(writes.allSatisfy { Self.body($0).first != 0x0E }, "\(writes.map { Self.body($0) })")
        // And RESUME is not advertised as readable.
        #expect(await handler.hamlibFunctionMasks().get & (1 << 28) == 0)
        #expect(await handler.hamlibFunctionMasks().set & (1 << 28) != 0)
    }

    /// Reading RESUME is refused before any I/O; setting it still works.
    @Test func scanResumeReadIsRefusedWithoutIO() async throws {
        let rig = try RigController(radio: .Icom.ic7100(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        await #expect(throws: RigError.self) { _ = try await proto.getFunction(.scanResume) }
        #expect(await mock.recordedWrites.isEmpty)

        let address = await proto.civAddress
        let on = Data([0xFE, 0xFE, address, 0xE0, 0x0E, 0xD3, 0xFD])
        await mock.setResponse(for: on, response: Data([0xFE, 0xFE, 0xE0, address, 0xFB, 0xFD]))
        try await proto.setFunction(.scanResume, enabled: true)
        #expect(await mock.recordedWrites == [on])
    }

    /// The IC-746 family and IC-R8600 declare RESUME in has_get_func, so
    /// dump_state keeps it (as rigctld's would), but a read still sends nothing.
    @Test func ic746KeepsHamlibsGetMaskButRefusesTheRead() async throws {
        let rig = try RigController(radio: .Icom.ic746PRO(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.hamlibFunctionMasks().get & (1 << 28) != 0)
        #expect(await handler.handle(.getFunc(name: "RESUME")).returnCode != .ok)
        #expect(await mock.recordedWrites.isEmpty)
    }
}
