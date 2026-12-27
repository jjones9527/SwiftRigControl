import Foundation
import Testing
@testable import RigControl

/// `THFamilyCAT.selectVFO` (TH-F6A / TH-F7E) against Hamlib ba5c3640c
/// `th_set_vfo` (th.c:411-447): `BC 0` for A / Main, `BC 1` for B / Sub, one
/// transaction, no `VMC`.
@Suite struct THFamilySelectVFOTests {

    private func makeProtocol() async throws -> (THFamilyCAT, MockTransport) {
        let transport = MockTransport()
        let proto = THFamilyCAT(transport: transport, capabilities: .full)
        try await proto.connect()
        await transport.reset()
        return (proto, transport)
    }

    private static func line(_ text: String) -> Data { Data((text + "\r").utf8) }

    @Test(arguments: [(VFO.a, "BC 0"), (VFO.main, "BC 0"), (VFO.b, "BC 1"), (VFO.sub, "BC 1")])
    func sendsControlBand(vfo: VFO, command: String) async throws {
        let (proto, transport) = try await makeProtocol()
        await transport.setResponse(for: Self.line(command), response: Self.line(command))

        try await proto.selectVFO(vfo)

        #expect(await transport.recordedWrites == [Self.line(command)])
    }

    @Test func acceptsBandAndPTTBandReply() async throws {
        // The radio may answer `BC c,x`; Hamlib checks only the first two characters.
        let (proto, transport) = try await makeProtocol()
        await transport.setResponse(for: Self.line("BC 1"), response: Self.line("BC 1,1"))

        try await proto.selectVFO(.b)

        #expect(await transport.recordedWrites == [Self.line("BC 1")])
    }

    @Test(arguments: ["N", "?", "E"])
    func rejectsErrorReply(reply: String) async throws {
        let (proto, transport) = try await makeProtocol()
        await transport.setResponse(for: Self.line("BC 0"), response: Self.line(reply))

        await #expect(throws: RigError.self) { try await proto.selectVFO(.a) }
    }

    @Test func rejectsReplyToAnotherCommand() async throws {
        let (proto, transport) = try await makeProtocol()
        await transport.setResponse(for: Self.line("BC 0"), response: Self.line("FQ 00146000000,1"))

        await #expect(throws: RigError.invalidResponse) { try await proto.selectVFO(.a) }
    }
}
