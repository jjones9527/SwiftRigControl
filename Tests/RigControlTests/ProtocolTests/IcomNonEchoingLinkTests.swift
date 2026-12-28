import Foundation
import Testing
@testable import RigControl

/// Every Icom definition but the IC-92D declares `echoesCommands: true`, but
/// many links do not echo: the ID-51 on its USB cable, an IC-7300 with "CI-V
/// USB Echo Back" off, Icom LAN. The receive loop treats the echo as optional
/// (the first frame that answers the command is the reply), so such a link
/// must not cost a read timeout per command waiting for an echo that never
/// comes. Hamlib behaves the same once it has learned the link does not echo
/// (`frame.c:303`, `445` at `ba5c3640c`). Mock-tested only.
@Suite struct IcomNonEchoingLinkTests {

    /// Answers each write once, with no echo. A read with nothing queued
    /// stands for a real port's timeout: it waits `timeout` and counts it.
    private actor NoEchoTransport: SerialTransport {
        let radio: UInt8
        private var queued: [Data] = []
        private var open = false
        private(set) var writes: [Data] = []
        private(set) var timedOutReads = 0

        init(radio: UInt8) { self.radio = radio }

        var isOpen: Bool { open }
        func open() async throws { open = true }
        func close() async { open = false }
        func flush() async throws { queued.removeAll() }
        func setDTR(_ enabled: Bool) async throws {}
        func setRTS(_ enabled: Bool) async throws {}

        func write(_ data: Data) async throws {
            writes.append(data)
            let body = [UInt8](data.dropFirst(4).dropLast())
            if body == [0x03] {
                // 14.074 MHz
                queued.append(Data([0xFE, 0xFE, 0xE0, radio, 0x03, 0x00, 0x40, 0x07, 0x14, 0x00, 0xFD]))
            } else {
                queued.append(Data([0xFE, 0xFE, 0xE0, radio, 0xFB, 0xFD]))
            }
        }

        func read(timeout: TimeInterval) async throws -> Data {
            if !queued.isEmpty { return queued.removeFirst() }
            timedOutReads += 1
            try await Task.sleep(for: .seconds(timeout))
            throw RigError.timeout
        }

        func readUntil(terminator: UInt8, timeout: TimeInterval) async throws -> Data {
            try await read(timeout: timeout)
        }
    }

    private func exercise(_ definition: RadioDefinition, radio: UInt8) async throws {
        let transport = NoEchoTransport(radio: radio)
        let proto = try #require(definition.createProtocol(transport: transport) as? IcomCIVProtocol)
        #expect(await proto.commandSet.echoesCommands)
        try await proto.connect()
        // A 10 s timeout makes one missed-echo wait alone break the 5 s
        // bound below, which leaves a loaded runner plenty of room.
        await proto.setResponseTimeout(10)

        let clock = ContinuousClock()
        let elapsed = try await clock.measure {
            for _ in 0..<5 {
                #expect(try await proto.getFrequency(vfo: .a) == 14_074_000)
                try await proto.setFrequency(14_074_000, vfo: .a)
            }
        }

        #expect(await transport.timedOutReads == 0)
        // Ten commands (plus their selects) against a 10 s response timeout.
        #expect(elapsed < .seconds(5))
        #expect(await proto.linkEchoes == false)
    }

    @Test func id51OnItsUSBCableWaitsForNoEcho() async throws {
        try await exercise(RadioDefinition.Icom.id51(), radio: 0x86)
    }

    @Test func ic7300WithUSBEchoBackOffWaitsForNoEcho() async throws {
        try await exercise(RadioDefinition.Icom.ic7300(), radio: 0x94)
    }
}
