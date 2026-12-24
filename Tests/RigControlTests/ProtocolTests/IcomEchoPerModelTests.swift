import Foundation
import Testing
@testable import RigControl

/// Per-model echo skipping (`echoesCommands`).
///
/// Hamlib reads back and discards its own frame on every Icom unless the
/// open-time probe finds no echo (`frame.c:303`, `icom.c:728-765`,
/// `icom.c:1095` at `ba5c3640c`), and drops a frame identical to the one it
/// sent while waiting for the reply (`frame.c:504-508`). The single-wire
/// CI-V jack always reads back, so a radio driven through it sends the echo
/// before every reply. Through v1.6.0 every radio here but the IC-7100,
/// IC-705, IC-7600, IC-7400 and IC-9700 had the flag off, and the echo was
/// read as the reply: a set failed as "rejected".
@Suite struct IcomEchoPerModelTests {

    /// The only radio Hamlib marks `serial_full_duplex` (`ic92d.c:93`).
    static let fullDuplexModels: Set<String> = ["IC-92D"]

    /// Radios that have only the CI-V jack (no USB port in the radio). They
    /// always echo, so these are also exercised on the wire below.
    static let civJackRadios: [@Sendable () -> RadioDefinition] = [
        { .Icom.ic746() }, { .Icom.ic746PRO() }, { .Icom.ic756() }, { .Icom.ic756PRO() },
        { .Icom.ic756PROII() }, { .Icom.ic756PROIII() }, { .Icom.ic718() },
        { .Icom.ic706MKIIG() }, { .Icom.ic7400() },
    ]

    private func echoFlag(_ definition: RadioDefinition) async throws -> Bool {
        let proto = try #require(definition.createProtocol(transport: MockTransport()) as? IcomCIVProtocol,
                                 "\(definition.model) is not a CI-V radio")
        return await proto.commandSet.echoesCommands
    }

    @Test func everyIcomAndXieguDefinitionSkipsTheEchoExceptTheIC92D() async throws {
        let definitions = RadioDefinition.Icom.allRadios + RadioDefinition.Xiegu.allRadios
        #expect(definitions.count == 55)  // 52 Icom + 3 Xiegu: a new radio must be checked here
        for definition in definitions {
            let expected = !Self.fullDuplexModels.contains(definition.model)
            #expect(try await echoFlag(definition) == expected, "\(definition.model)")
        }
    }

    @Test func civJackRadiosSkipTheEcho() async throws {
        for make in Self.civJackRadios {
            #expect(try await echoFlag(make()), "\(make().model)")
        }
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD])
    }

    private func ack(_ address: UInt8) -> Data {
        Data([0xFE, 0xFE, 0xE0, address, 0xFB, 0xFD])
    }

    private func make(_ definition: RadioDefinition) async throws -> (IcomCIVProtocol, MockTransport, UInt8) {
        let mock = MockTransport()
        let rig = try #require(definition.createProtocol(transport: mock) as? IcomCIVProtocol)
        try await mock.open()
        return (rig, mock, await rig.civAddress)
    }

    /// `1C 00 01`, its echo, then the ACK: the key succeeds and only the one
    /// frame goes out.
    @Test func keyingSucceedsWhenTheBusEchoesTheCommand() async throws {
        for make in Self.civJackRadios {
            let (rig, mock, address) = try await self.make(make())
            let key = frame(address, [0x1C, 0x00, 0x01])
            await mock.setChunkedResponse([key, ack(address)])
            try await rig.setPTT(true)
            #expect(await mock.recordedWrites == [key], "\(make().model)")
        }
    }

    /// A read: `03`, its echo, then the frequency reply.
    @Test func frequencyReadSucceedsWhenTheBusEchoesTheCommand() async throws {
        let (rig, mock, address) = try await make(.Icom.ic718())
        let read = frame(address, [0x03])
        let reply = Data([0xFE, 0xFE, 0xE0, address, 0x03, 0x00, 0x40, 0x07, 0x14, 0x00, 0xFD])
        await mock.setChunkedResponse([read, reply])
        #expect(try await rig.getFrequency(vfo: .a) == 14_074_000)
        #expect(await mock.recordedWrites == [read])
    }

    /// The same radios on a link that does not echo (a full-duplex
    /// interface): the reply is read directly.
    @Test func keyingSucceedsWithoutAnEcho() async throws {
        for make in Self.civJackRadios {
            let (rig, mock, address) = try await self.make(make())
            await mock.setChunkedResponse([ack(address)])
            try await rig.setPTT(true)
            #expect(await mock.recordedWrites == [frame(address, [0x1C, 0x00, 0x01])], "\(make().model)")
        }
    }
}
