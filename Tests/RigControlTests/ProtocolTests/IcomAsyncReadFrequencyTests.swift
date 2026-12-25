import Foundation
import Testing
@testable import RigControl

/// Hamlib decodes an unsolicited `0x03` as a frequency, as it does `0x00`
/// (`icom_process_async_frame`, `icom.c:9733` at `ba5c3640c`), but only for
/// frames addressed to the broadcast address `0x00` (`icom_is_async_frame`,
/// `icom.c:9689-9702`). A `0x03` read reply (to `E0`) and the echo of the
/// read (to the radio) are not broadcasts.
@Suite struct IcomAsyncReadFrequencyTests {

    private static let radio: UInt8 = 0x88   // IC-7100
    private static let bcd7075: [UInt8] = [0x00, 0x50, 0x07, 0x07, 0x00]
    private static let bcd14074: [UInt8] = [0x00, 0x40, 0x07, 0x14, 0x00]

    private static func frame(to: UInt8, from: UInt8, _ body: [UInt8]) -> Data {
        Data([0xFE, 0xFE, to, from] + body + [0xFD])
    }

    private func ic7100() async throws -> (MockTransport, IcomCIVProtocol) {
        let mock = MockTransport()
        let proto = try #require(RadioDefinition.Icom.ic7100().createProtocol(transport: mock) as? IcomCIVProtocol)
        try await mock.open()
        await mock.reset()
        return (mock, proto)
    }

    @Test func broadcastReadFrequencyIsAFrequency() async throws {
        let (_, proto) = try await ic7100()
        let frame = try CIVFrame.parse(Self.frame(to: 0x00, from: Self.radio, [0x03] + Self.bcd7075))
        #expect(try await proto.asyncState(for: frame) == .frequency(vfo: .a, hz: 7_075_000))
    }

    @Test func readReplyAndEchoAreNotAsyncState() async throws {
        let (_, proto) = try await ic7100()
        let reply = try CIVFrame.parse(Self.frame(to: 0xE0, from: Self.radio, [0x03] + Self.bcd14074))
        let echo = try CIVFrame.parse(Self.frame(to: Self.radio, from: 0xE0, [0x03]))
        #expect(try await proto.asyncState(for: reply) == nil)
        #expect(try await proto.asyncState(for: echo) == nil)
    }

    /// A `03` broadcast between the echo and the reply of a frequency read
    /// reaches the async handler as 7.075 MHz; the read still returns its
    /// own reply.
    @Test func broadcastBetweenEchoAndReplyIsDecodedAndReplyReturned() async throws {
        let (mock, proto) = try await ic7100()
        let states = StateLog()
        await proto.setAsyncFrameHandler { frame in
            await states.append(try? await proto.asyncState(for: frame))
        }
        await mock.setChunkedResponse([
            Self.frame(to: Self.radio, from: 0xE0, [0x07, 0x00]), Self.frame(to: 0xE0, from: Self.radio, [0xFB]),
            Self.frame(to: Self.radio, from: 0xE0, [0x03]),
            Self.frame(to: 0x00, from: Self.radio, [0x03] + Self.bcd7075),
            Self.frame(to: 0xE0, from: Self.radio, [0x03] + Self.bcd14074),
        ])
        #expect(try await proto.getFrequency(vfo: .a) == 14_074_000)
        #expect(await states.states == [.frequency(vfo: .a, hz: 7_075_000)])
    }
}

private actor StateLog {
    var states: [IcomCIVProtocol.AsyncState?] = []
    func append(_ state: IcomCIVProtocol.AsyncState?) { states.append(state) }
}
