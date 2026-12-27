import Foundation
import Testing
@testable import RigControl

/// Split refusals answer Hamlib `ba5c3640c`'s error code.
@Suite struct RigctldSplitRefusalCodeTests {

    private let parser = RigctldCommandParser()

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: parser))
    }

    /// TH-D72: any TX VFO but B is `RPRT -1` (`thd72.c:268-271`), with
    /// nothing sent; was `RPRT -11`. `S 1 Sub` is VFO B after `vfo_fixup`.
    @Test(arguments: ["S 1 VFOA", "S 1 Main"])
    func thd72RefusesTXVFOAWithInvalidParameter(line: String) async throws {
        let rig = try RigController(radio: .Kenwood.thd72, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        let response = try await run(line, handler)
        #expect(response.returnCode == .invalidParam)
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// Other non-Icom radios keep `RPRT -11` (Hamlib: FT-897, K3 measured
    /// `-11`; the TS-590SG, FT-991, FTDX-101D, FT-710 and KX3 reverse split,
    /// not modelled).
    @Test func otherRadiosKeepNotAvailable() async throws {
        let rig = try RigController(radio: .Yaesu.ft897, connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(try await run("S 1 VFOA", handler).returnCode == .notSupported)
    }

    /// IC-9100 mode set: a refused or malformed mode pre-read is `RPRT -9`,
    /// as Hamlib (`icom.c:2756-2760`, `2933-2958`); was `-8`. A NAK to `04`,
    /// a NAK to `1A 06`, and the ACK-only fake's bare ACK to `1A 06` (`X` there:
    /// Hamlib `RPRT -9`).
    @Test(arguments: [("M USB 0", [UInt8(0x04)]), ("M USB 0", [0x1A, 0x06]), ("X USB 0", [0x1A, 0x06])])
    func ic9100RefusedModeReadIsRejected(line: String, refused: [UInt8]) async throws {
        let mock = MockTransport()
        let rig = try RigController(radio: .Icom.ic9100(), transport: mock)
        try await rig.connect()
        await mock.reset()
        let address = try #require(await (rig.rawProtocol as? IcomCIVProtocol)?.civAddress)
        let frame = { (body: [UInt8]) in Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
        let reply = { (body: [UInt8]) in Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }
        await mock.setResponse(for: frame([0x16, 0x5A]), response: reply([0x16, 0x5A, 0x00]))
        await mock.setResponse(for: frame([0x0F, 0x01]), response: reply([0xFB]))
        await mock.setResponse(for: frame([0x04]), response: reply([0x04, 0x01, 0x01]))
        await mock.setResponse(for: frame([0x1A, 0x03]), response: reply([0x1A, 0x03, 0x28]))
        await mock.setResponse(for: frame([0x1A, 0x06]), response: reply([0x1A, 0x06, 0x00, 0x01]))
        await mock.setResponse(for: frame(refused), response: reply(line.hasPrefix("X") ? [0xFB] : [0xFA]))
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(try await run(line, handler).returnCode == .rejected)
    }
}
