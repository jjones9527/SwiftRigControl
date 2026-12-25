import Foundation
import Testing
@testable import RigControl

/// Controller (source) address. Hamlib's `icom_controller_id` returns `0x80`
/// for `serial_full_duplex` radios and `CTRLID` (`0xE0`) otherwise
/// (`rigs/icom/frame.c:178-182` at `ba5c3640c`); only the IC-92D sets
/// `serial_full_duplex` (`ic92d.c:93`). Mock-tested only.
@Suite struct IcomControllerAddressTests {

    private func connect(_ definition: RadioDefinition) async throws -> (MockTransport, IcomCIVProtocol) {
        let mock = MockTransport()
        let proto = try #require(definition.createProtocol(transport: mock) as? IcomCIVProtocol)
        try await mock.open()
        await mock.reset()
        return (mock, proto)
    }

    @Test func ic92dSendsFromControllerAddress0x80() async throws {
        let (mock, ic92d) = try await connect(.Icom.ic92D())
        // FE FE 80 01 03 <14.074 MHz> FD: the radio answers the 0x80 controller.
        await mock.setResponse(for: Data([0xFE, 0xFE, 0x01, 0x80, 0x03, 0xFD]),
                               response: Data([0xFE, 0xFE, 0x80, 0x01, 0x03, 0x00, 0x00, 0x52, 0x45, 0x01, 0xFD]))

        #expect(try await ic92d.getFrequency(vfo: .a) == 145_520_000)
        #expect(await mock.recordedWrites.last == Data([0xFE, 0xFE, 0x01, 0x80, 0x03, 0xFD]))
        for write in await mock.recordedWrites {
            #expect(write[3] == 0x80, "\(write.map { String(format: "%02X", $0) })")
        }
    }

    @Test func ic92dSetFrequencyFrameBytes() async throws {
        let (mock, ic92d) = try await connect(.Icom.ic92D())

        try await ic92d.setFrequency(145_520_000, vfo: .a)
        #expect(await mock.recordedWrites.last
                == Data([0xFE, 0xFE, 0x01, 0x80, 0x05, 0x00, 0x00, 0x52, 0x45, 0x01, 0xFD]))
    }

    /// A reply with only one `FE` is restored when addressed to the 0x80
    /// controller, as `icom_normalize_incoming` does (`frame.c:187-197`).
    @Test func ic92dSinglePreambleReplyToItsControllerIsRestored() {
        let reply = Data([0xFE, 0x80, 0x01, 0xFB, 0xFD])
        #expect(IcomCIVProtocol.restoringSinglePreamble(reply, echoOf: nil, controller: 0x80)
                == Data([0xFE, 0xFE, 0x80, 0x01, 0xFB, 0xFD]))
        #expect(IcomCIVProtocol.restoringSinglePreamble(reply, echoOf: nil) == reply)
    }

    /// Every other Icom and Xiegu definition keeps `0xE0`.
    @Test func everyOtherDefinitionSendsFromE0() async throws {
        for definition in RadioDefinition.Icom.allRadios + RadioDefinition.Xiegu.allRadios {
            let proto = try #require(definition.createProtocol(transport: MockTransport()) as? IcomCIVProtocol)
            let expected: UInt8 = definition.model == "IC-92D" ? 0x80 : 0xE0
            #expect(await proto.commandSet.controllerAddress == expected, "\(definition.model)")
        }
    }

    @Test func ic7100FrameBytesUnchanged() async throws {
        let (mock, ic7100) = try await connect(.Icom.ic7100())
        await mock.setChunkedResponse([
            Data([0xFE, 0xFE, 0x88, 0xE0, 0x07, 0x00, 0xFD]), Data([0xFE, 0xFE, 0xE0, 0x88, 0xFB, 0xFD]),
            Data([0xFE, 0xFE, 0x88, 0xE0, 0x03, 0xFD]),
            Data([0xFE, 0xFE, 0xE0, 0x88, 0x03, 0x00, 0x40, 0x07, 0x14, 0x00, 0xFD]),
        ])
        #expect(try await ic7100.getFrequency(vfo: .a) == 14_074_000)
        #expect(await mock.recordedWrites == [
            Data([0xFE, 0xFE, 0x88, 0xE0, 0x07, 0x00, 0xFD]), Data([0xFE, 0xFE, 0x88, 0xE0, 0x03, 0xFD]),
        ])
    }
}
