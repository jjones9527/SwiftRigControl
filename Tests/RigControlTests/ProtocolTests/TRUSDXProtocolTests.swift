import Foundation
import Testing
@testable import RigControl

/// The (tr)uSDX frames as traced from Hamlib's `rigctl -m 2055` (`trusdx.c`).
@Suite struct TRUSDXProtocolTests {

    private static func replies(_ values: [String]) -> [(TimeInterval, Data)] {
        values.map { (0, Data($0.utf8)) }
    }

    private func make() async throws -> (ScriptedDelayTransport, TRUSDXProtocol) {
        let transport = ScriptedDelayTransport()
        await transport.setUnscripted(nil)
        let radio = TRUSDXProtocol(transport: transport)
        await transport.script(Self.replies(["ID020;"]))
        try await radio.connect()
        return (transport, radio)
    }

    /// What the protocol wrote after the identity read made by `connect`.
    private func sent(_ transport: ScriptedDelayTransport) async -> [String] {
        Array(await transport.writes.dropFirst())
    }

    @Test func catalogMatchesHamlibModel2055() {
        let radio = RadioDefinition.DL2MAN.truSDX
        #expect(radio.manufacturer == .dl2man)
        #expect(radio.defaultBaudRate == 115_200)
        #expect(radio.capabilities.supportedModes == [.lsb, .usb, .cw, .am, .fm])
        #expect(!radio.capabilities.hasVFOB)
        #expect(radio.capabilities.maxPower == 5)
        #expect(radio.verificationStatus == .definition)
        #expect(RadioDefinition.allSupportedRadios.contains { $0.model == "truSDX" })
    }

    @Test func connectRequiresTheTruSDXIdentity() async throws {
        let transport = ScriptedDelayTransport()
        await transport.setUnscripted(nil)
        let radio = TRUSDXProtocol(transport: transport)
        await transport.script(Self.replies(["ID019;"]))
        await #expect(throws: RigError.invalidResponse) { try await radio.connect() }
        #expect(await transport.writes == ["ID;"])
    }

    @Test func changedFrequencyIsReadThenWrittenAndVerified() async throws {
        let (transport, radio) = try await make()
        await transport.script(Self.replies(["FA00014074000;", "ID020;"]))
        try await radio.setFrequency(7_074_000, vfo: .a)
        #expect(await sent(transport) == ["FA;", "FA00007074000;", "ID;"])
    }

    @Test func unchangedFrequencyIsNotWritten() async throws {
        let (transport, radio) = try await make()
        await transport.script(Self.replies(["FA00014074000;"]))
        try await radio.setFrequency(14_074_000, vfo: .a)
        #expect(await sent(transport) == ["FA;"])
    }

    @Test func modeIsReadFirstAndOnlyWrittenWhenDifferent() async throws {
        let (transport, radio) = try await make()
        await transport.script(Self.replies(["MD2;", "ID020;", "MD2;"]))
        try await radio.setMode(.lsb, vfo: .a)
        try await radio.setMode(.usb, vfo: .a)
        #expect(await sent(transport) == ["MD;", "MD1;", "ID;", "MD;"])
    }

    @Test(arguments: zip(["MD1;", "MD2;", "MD3;", "MD4;", "MD5;"], [Mode.lsb, .usb, .cw, .fm, .am]))
    func modeReadback(reply: String, mode: Mode) async throws {
        let (transport, radio) = try await make()
        await transport.script(Self.replies([reply]))
        #expect(try await radio.getMode(vfo: .a) == mode)
    }

    @Test(arguments: [Mode.dataUSB, .cwR, .rtty])
    func modesHamlibRefusesWriteNothing(mode: Mode) async throws {
        let (transport, radio) = try await make()
        await #expect(throws: RigError.self) { try await radio.setMode(mode, vfo: .a) }
        #expect(await sent(transport).isEmpty)
    }

    @Test func pttOnIsVerifiedAndPttOffIsNot() async throws {
        let (transport, radio) = try await make()
        await transport.script(Self.replies(["ID020;"]))
        try await radio.setPTT(true)
        try await radio.setPTT(false)
        #expect(await sent(transport) == ["TX;", "ID;", "RX;"])
        #expect(try await radio.getPTT() == false)
    }

    @Test func refusedSetCommandIsAnError() async throws {
        let (transport, radio) = try await make()
        await transport.script(Self.replies(["?;"]))
        await #expect(throws: RigError.self) { try await radio.setPTT(true) }
    }

    @Test func onlyVFOAExists() async throws {
        let (transport, radio) = try await make()
        await #expect(throws: RigError.self) { try await radio.setFrequency(7_074_000, vfo: .b) }
        await #expect(throws: RigError.self) { try await radio.selectVFO(.b) }
        #expect(await sent(transport).isEmpty)
    }

    @Test func powerOnOnly() async throws {
        let (transport, radio) = try await make()
        await transport.script(Self.replies([]))
        try await radio.setPowerState(true)
        await #expect(throws: RigError.self) { try await radio.setPowerState(false) }
        #expect(await sent(transport) == ["PS1;"])
    }
}
