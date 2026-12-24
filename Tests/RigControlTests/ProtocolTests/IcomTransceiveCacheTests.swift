import Foundation
import Testing
@testable import RigControl

/// CI-V transceive frames (`00` frequency, `01` mode) carry no VFO: they
/// report whichever VFO the operator is on. Hamlib fires them for
/// `RIG_VFO_CURR` (`icom_process_async_frame`, `rigs/icom/icom.c:9732-9764`,
/// Hamlib `ba5c3640c`) and notes there is "no way to tell which VFO we're
/// on" (`src/event.c:824-825`). The controller cached them as VFO A, so with
/// VFO B selected a dial turn on B was returned for A.
@Suite struct IcomTransceiveCacheTests {

    private static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    private static func makeIC9700() async throws -> (RigController, EchoingCIVRadio) {
        let radio = EchoingCIVRadio()
        let bands = IC9700BandsModel()
        await radio.setResponder { body, radio in bands.answer(body, radio) }
        let rig = try RigController(radio: .Icom.ic9700(civAddress: nil), transport: radio)
        try await rig.connect()
        return (rig, radio)
    }

    /// Command bodies (between the addresses and `FD`) written after `start`.
    private static func sent(_ radio: EchoingCIVRadio, from start: Int) async -> [String] {
        await radio.wire.dropFirst(start).filter(\.sent).map { hex(Array($0.bytes[4..<($0.bytes.count - 1)])) }
    }

    /// A CI-V transceive `00` frame reports the dial of whichever VFO the
    /// operator is on. With VFO B selected it must not be cached as `.a`.
    @Test func ic9700TransceiveFrequencyIsNotCachedAsA() async throws {
        let (rig, radio) = try await Self.makeIC9700()
        try await rig.selectVFO(.b)
        // The operator turns VFO B's dial; the broadcast follows the next reply.
        await radio.setUnsolicitedAfter { frame, _ in
            guard frame.count == 7, frame[4] == 0x1C, frame[5] == 0x00 else { return [] }
            return [[0xFE, 0xFE, 0x00, 0xA2, 0x00] + BCDEncoding.encodeFrequency(446_500_000) + [0xFD]]
        }
        let stream = rig.events
        let collector = Task<[RigStateEvent], Never> {
            var seen: [RigStateEvent] = []
            for await event in stream {
                if case .frequencyChanged = event { seen.append(event); break }
            }
            return seen
        }
        try await Task.sleep(nanoseconds: 50_000_000)   // let the subscriber register
        _ = try await rig.isPTTEnabled()
        _ = try await rig.power()   // reads past the queued broadcast
        let timeout = Task { try await Task.sleep(nanoseconds: 500_000_000); collector.cancel() }
        let events = await collector.value
        timeout.cancel()
        // The event names the selected VFO, as Hamlib's names RIG_VFO_CURR.
        if case .frequencyChanged(let vfo, let hz)? = events.first {
            #expect(vfo == .b)
            #expect(hz == 446_500_000)
        } else {
            Issue.record("No frequency event for the transceive frame")
        }

        let start = await radio.wire.count
        let hz = try await rig.frequency(vfo: .a)
        #expect(hz != 446_500_000, "VFO B's transceive frequency was returned for VFO A")
        #expect(await Self.sent(radio, from: start) == ["25 01"])
    }

    @Test func ic9700TransceiveModeIsNotCachedAsA() async throws {
        let (rig, radio) = try await Self.makeIC9700()
        try await rig.selectVFO(.b)
        await radio.setUnsolicitedAfter { frame, _ in
            guard frame.count == 7, frame[4] == 0x1C, frame[5] == 0x00 else { return [] }
            return [[0xFE, 0xFE, 0x00, 0xA2, 0x01, CIVFrame.ModeCode.am, 0x01, 0xFD]]
        }
        _ = try await rig.isPTTEnabled()
        _ = try await rig.power()   // reads past the queued broadcast

        let start = await radio.wire.count
        #expect(try await rig.mode(vfo: .a) == .dstar)
        #expect(await Self.sent(radio, from: start) == ["26 01"])
    }
}
