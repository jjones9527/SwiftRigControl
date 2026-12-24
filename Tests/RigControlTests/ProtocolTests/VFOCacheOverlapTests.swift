import Foundation
import Testing
@testable import RigControl

/// The controller caches frequency and mode per VFO name (`freq_<vfo>`,
/// `mode_<vfo>`) for 0.5 s, but VFO names overlap on real radios. On the
/// IC-9700 `.a` is the selected band's selected VFO (`25 00`) and `.main` is
/// the Main band's current VFO (`07 D0` then `03` / `05`); on Kenwood `.a`
/// and `.main` are both `FA`. A write through one name, or a VFO selection,
/// must not leave another name's cached value in place.
///
/// Hamlib's cache invalidates overlapping entries on every update
/// (`route_independent_cache`, `src/cache.c:171-245`) and every relative
/// entry on a VFO selection (`src/cache.c:1076-1081`), Hamlib `ba5c3640c`.
@Suite struct VFOCacheOverlapTests {

    private static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    private static func makeIC9700() async throws -> (RigController, EchoingCIVRadio, IC9700BandsModel) {
        let radio = EchoingCIVRadio()
        let bands = IC9700BandsModel()
        await radio.setResponder { body, radio in bands.answer(body, radio) }
        let rig = try RigController(radio: .Icom.ic9700(civAddress: nil), transport: radio)
        try await rig.connect()
        return (rig, radio, bands)
    }

    /// Command bodies (between the addresses and `FD`) written after `start`.
    private static func sent(_ radio: EchoingCIVRadio, from start: Int) async -> [String] {
        await radio.wire.dropFirst(start).filter(\.sent).map { hex(Array($0.bytes[4..<($0.bytes.count - 1)])) }
    }

    // MARK: - IC-9700 frequency

    @Test func ic9700MainWriteIsSeenByAReadOfA() async throws {
        let (rig, radio, _) = try await Self.makeIC9700()
        #expect(try await rig.frequency(vfo: .a) == 444_100_000)

        try await rig.setFrequency(445_000_000, vfo: .main)
        let start = await radio.wire.count
        #expect(try await rig.frequency(vfo: .a) == 445_000_000)
        #expect(await Self.sent(radio, from: start) == ["25 00"])
    }

    @Test func ic9700AWriteIsSeenByAReadOfMain() async throws {
        let (rig, radio, _) = try await Self.makeIC9700()
        #expect(try await rig.frequency(vfo: .main) == 444_100_000)

        try await rig.setFrequency(445_000_000, vfo: .a)
        let start = await radio.wire.count
        #expect(try await rig.frequency(vfo: .main) == 445_000_000)
        #expect(await Self.sent(radio, from: start) == ["07 d0", "03"])
    }

    @Test func ic9700SelectingSubRereadsA() async throws {
        let (rig, radio, _) = try await Self.makeIC9700()
        #expect(try await rig.frequency(vfo: .a) == 444_100_000)

        try await rig.selectVFO(.sub)
        let start = await radio.wire.count
        // After selectVFO(.sub), `.a` is the Sub band's VFO A.
        #expect(try await rig.frequency(vfo: .a) == 145_030_000)
        #expect(await Self.sent(radio, from: start) == ["07 00", "03"])
    }

    // MARK: - IC-9700 mode

    @Test func ic9700MainModeWriteIsSeenByAReadOfA() async throws {
        let (rig, radio, _) = try await Self.makeIC9700()
        #expect(try await rig.mode(vfo: .a) == .dstar)

        try await rig.setMode(.fm, vfo: .main)
        let start = await radio.wire.count
        #expect(try await rig.mode(vfo: .a) == .fm)
        #expect(await Self.sent(radio, from: start) == ["26 00"])
    }

    @Test func ic9700AModeWriteIsSeenByAReadOfMain() async throws {
        let (rig, radio, _) = try await Self.makeIC9700()
        #expect(try await rig.mode(vfo: .main) == .dstar)

        try await rig.setMode(.fm, vfo: .a)
        let start = await radio.wire.count
        #expect(try await rig.mode(vfo: .main) == .fm)
        #expect(await Self.sent(radio, from: start).first == "07 d0")
    }

    @Test func ic9700SelectingSubRereadsTheModeOfA() async throws {
        let (rig, radio, bands) = try await Self.makeIC9700()
        #expect(try await rig.mode(vfo: .a) == .dstar)
        // Give the Sub band a different mode so a stale answer shows.
        try await rig.setMode(.fm, vfo: .sub)
        #expect(bands.subSelected.mode == CIVFrame.ModeCode.fm)

        try await rig.selectVFO(.sub)
        let start = await radio.wire.count
        #expect(try await rig.mode(vfo: .a) == .fm)
        #expect(await Self.sent(radio, from: start).prefix(2) == ["07 00", "04"])
    }

    // MARK: - Non-Icom (Kenwood: `.a` and `.main` are both `FA`)

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }

    @Test func kenwoodOverlapAndPlainAB() async throws {
        let rig = try RigController(radio: .Kenwood.ts590SG, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID023;"))
        await mock.setResponse(for: Self.ascii("FA;"), response: Self.ascii("FA00014074000;"))
        await mock.setResponse(for: Self.ascii("FB;"), response: Self.ascii("FB00007074000;"))

        #expect(try await rig.frequency(vfo: .a) == 14_074_000)
        #expect(try await rig.frequency(vfo: .b) == 7_074_000)

        // Write through `.main` (FA); `.a` must be read again.
        try await rig.setFrequency(14_200_000, vfo: .main)
        await mock.setResponse(for: Self.ascii("FA;"), response: Self.ascii("FA00014200000;"))
        #expect(try await rig.frequency(vfo: .a) == 14_200_000)

        // Plain A/B still read the right registers after a B write.
        try await rig.setFrequency(7_100_000, vfo: .b)
        await mock.setResponse(for: Self.ascii("FB;"), response: Self.ascii("FB00007100000;"))
        #expect(try await rig.frequency(vfo: .a) == 14_200_000)
        #expect(try await rig.frequency(vfo: .b) == 7_100_000)
        #expect(await mock.recordedWrites.filter { $0 == Self.ascii("FA;") }.count == 3)
    }

    // MARK: - Poller

    /// The family invalidation must not make the poller report a change on
    /// a VFO that a write did not touch.
    @Test func writeDoesNotMakeThePollerReportAnUnchangedVFO() async throws {
        let rig = try RigController(radio: .Kenwood.ts590SG, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.setResponse(for: Self.ascii("ID;"), response: Self.ascii("ID023;"))
        await mock.setResponse(for: Self.ascii("FA;"), response: Self.ascii("FA00014074000;"))

        // Subscribe before polling starts and wait for the first poll's own
        // event, rather than sleeping and hoping it has happened: under a
        // loaded parallel run the first poll can take longer than any fixed
        // delay, and its event then lands after the write's.
        let stream = rig.events
        let (firstPoll, firstPollSeen) = AsyncStream<Void>.makeStream()
        let collector = Task<[UInt64], Never> {
            var seen: [UInt64] = []
            for await event in stream {
                if case .frequencyChanged(_, let hz) = event {
                    seen.append(hz)
                    if seen.count == 1 { firstPollSeen.yield() }
                }
            }
            return seen
        }
        await rig.startPolling(.init(signalStrength: nil, frequency: 0.05, mode: nil, ptt: nil))
        for await _ in firstPoll { break }   // the poller has published VFO A

        // A write to B: VFO A, which the poller reads, did not change.
        try await rig.setFrequency(7_100_000, vfo: .b)
        try await Task.sleep(nanoseconds: 300_000_000)   // six more poll ticks
        collector.cancel()
        await rig.stopPolling()
        let seen = await collector.value
        #expect(seen == [14_074_000, 7_100_000], "Unexpected frequency events: \(seen)")
    }
}
