import Foundation
import Testing
@testable import RigControl

/// A data frame that does not carry the command sent is a late or foreign
/// reply; Hamlib skips it and reads on (`frame.c:438-454`, upstream
/// `4a9adfd`). Through v1.4.1 it was returned, so every later reply was read
/// one frame behind. Found by the 2026-12-07 simulator audit.
@Suite struct IcomStrayReplyTests {

    private static let radio: UInt8 = 0x7A   // IC-7600 default CI-V address

    private func connect() async throws -> (MockTransport, IcomCIVProtocol) {
        let mock = MockTransport()
        let proto = try #require(RadioDefinition.Icom.ic7600().createProtocol(transport: mock) as? IcomCIVProtocol)
        try await mock.open()
        await mock.reset()
        return (mock, proto)
    }

    private static func reply(_ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, 0xE0, radio] + body + [0xFD])
    }

    @Test func aLateReplyToAnotherCommandIsSkipped() async throws {
        let (mock, ic7600) = try await connect()
        // A late `14 0A` level reply, then the ACK to split on.
        await mock.setChunkedResponse([Self.reply([0x14, 0x0A, 0x01, 0x28]), Self.reply([0xFB])])
        try await ic7600.setSplit(true)
    }

    @Test func aReplyForAnotherSubcommandIsSkipped() async throws {
        let (mock, ic7600) = try await connect()
        await mock.setChunkedResponse([Self.reply([0x14, 0x0A, 0x01, 0x28]), Self.reply([0x14, 0x0C, 0x01, 0x28])])
        let speed = try await ic7600.getCWSpeed()
        #expect(speed.wpm > 0)
    }

    @Test(arguments: [
        ([0xFB], [0x0F], false), ([0xFA], [0x0F], false), ([0x0F, 0x01], [0x0F], false),
        ([0x14, 0x0C, 0x00, 0x50], [0x14, 0x0C], false), ([0x14, 0x0A, 0x00, 0x50], [0x14, 0x0C], true),
        ([0x1A, 0x05, 0x01, 0x31, 0x01], [0x1A, 0x05], false), ([0x03, 0x00], [0x04], true),
        ([0x04], [0x03], false),
    ] as [([UInt8], [UInt8], Bool)])
    func strayRule(body: [UInt8], sent: [UInt8], stray: Bool) throws {
        let frame = try CIVFrame.parse(Self.reply(body))
        #expect(IcomCIVProtocol.isStrayReply(frame, after: CIVFrame(to: Self.radio, command: sent)) == stray)
    }
}
