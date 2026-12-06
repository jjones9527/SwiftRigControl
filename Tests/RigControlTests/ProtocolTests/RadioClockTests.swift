import Foundation
import Testing
@testable import RigControl

/// `set_clock` / `get_clock`: Icom `1A 05` menu items (icom.c:9161-9290,
/// addresses from each backend's icom_clock_cmds) and TH-D75 `RT`
/// (thd74.c:1807-1900), plus rigctld's timestamp grammar (rigctl_parse.c).
@Suite struct RadioClockTests {

    private func make(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = await proto.transport as! MockSerialTransport
        await mock.reset()
        return (rig, mock, await proto.civAddress)
    }
    private func frame(_ a: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, a, 0xE0] + body + [0xFD]) }
    private func reply(_ a: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, a] + body + [0xFD]) }

    @Test func ic7300WritesOffsetTimeThenDate() async throws {
        let (rig, mock, a) = try await make(.Icom.ic7300())
        // ic7300.c:183: date 00 94, time 00 95, offset 00 96. UTC-05:30, 14:30, 2026-12-06.
        let writes = [frame(a, [0x1A, 0x05, 0x00, 0x96, 0x05, 0x30, 0x01]),
                      frame(a, [0x1A, 0x05, 0x00, 0x95, 0x14, 0x30]),
                      frame(a, [0x1A, 0x05, 0x00, 0x94, 0x20, 0x26, 0x12, 0x06])]
        for w in writes { await mock.setResponse(for: w, response: reply(a, [0xFB])) }
        try await rig.setRadioClock(RigClock(year: 2026, month: 12, day: 6, hour: 14, minute: 30, second: 59, utcOffset: -530))
        #expect(await mock.recordedWrites == writes)
    }

    @Test func rejectedWriteFailsInsteadOfBeingIgnored() async throws {
        let (rig, mock, a) = try await make(.Icom.ic7300())
        await mock.setResponse(for: frame(a, [0x1A, 0x05, 0x00, 0x96, 0x00, 0x00, 0x00]), response: reply(a, [0xFA]))
        await #expect(throws: RigError.self) {
            try await rig.setRadioClock(RigClock(year: 2026, month: 12, day: 6, hour: 14, minute: 30))
        }
    }

    @Test func invalidFieldsDoNoIO() async throws {
        let (rig, mock, _) = try await make(.Icom.ic7300())
        for clock in [RigClock(year: 2026, month: 2, day: 29, hour: 0, minute: 0), RigClock(year: 2026, month: 12, day: 6, hour: 24, minute: 0),
                      RigClock(year: 1999, month: 1, day: 1, hour: 0, minute: 0), RigClock(year: 2026, month: 1, day: 1, hour: 0, minute: 0, utcOffset: 2460)] {
            await #expect(throws: RigError.self) { try await rig.setRadioClock(clock) }
        }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func readsDateTimeAndSignedOffset() async throws {
        let (rig, mock, a) = try await make(.Icom.ic9700())
        // ic9700.c:155: date 01 79, time 01 80, offset 01 84.
        await mock.setResponse(for: frame(a, [0x1A, 0x05, 0x01, 0x79]), response: reply(a, [0x1A, 0x05, 0x01, 0x79, 0x20, 0x26, 0x12, 0x06]))
        await mock.setResponse(for: frame(a, [0x1A, 0x05, 0x01, 0x80]), response: reply(a, [0x1A, 0x05, 0x01, 0x80, 0x09, 0x05]))
        await mock.setResponse(for: frame(a, [0x1A, 0x05, 0x01, 0x84]), response: reply(a, [0x1A, 0x05, 0x01, 0x84, 0x09, 0x30, 0x00]))
        #expect(try await rig.radioClock() == RigClock(year: 2026, month: 12, day: 6, hour: 9, minute: 5, second: 0, utcOffset: 930))
        await mock.setResponse(for: frame(a, [0x1A, 0x05, 0x01, 0x84]), response: reply(a, [0x1A, 0x05, 0x01, 0x84, 0x00, 0x00, 0x05]))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.radioClock() }
    }

    @Test func unsupportedModelsHaveNoClock() async throws {
        let (rig, mock, _) = try await make(.Icom.ic7410())
        #expect(await !rig.supportsRadioClock)
        await #expect(throws: RigError.self) { _ = try await rig.radioClock() }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func d75UsesRTBothWays() async throws {
        let rig = try RigController(radio: .Kenwood.thd75, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        func cr(_ s: String) -> Data { Data((s + "\r").utf8) }
        await mock.setResponse(for: cr("RT 261206143059"), response: cr("RT 261206143059"))
        try await rig.setRadioClock(RigClock(year: 2026, month: 12, day: 6, hour: 14, minute: 30, second: 59))
        await mock.setResponse(for: cr("RT"), response: cr("RT 261206143100"))
        #expect(try await rig.radioClock() == RigClock(year: 2026, month: 12, day: 6, hour: 14, minute: 31, second: 0))
        await #expect(throws: RigError.self) {
            try await rig.setRadioClock(RigClock(year: 2026, month: 12, day: 6, hour: 1, minute: 0, utcOffset: 100))
        }
        await mock.setResponse(for: cr("RT"), response: cr("RT 261306143100"))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.radioClock() }
        let d74 = try RigController(radio: .Kenwood.thd74, connection: .mock)
        try await d74.connect()
        #expect(await !d74.supportsRadioClock)
    }

    @Test func rigctldTimestampGrammar() {
        let p = RigctldCommandHandler.parseClockTimestamp
        #expect(p("2026-12-06T14:30:15.250+02:00") == RigClock(year: 2026, month: 12, day: 6, hour: 14, minute: 30, second: 15, utcOffset: 200))
        #expect(p("2026-12-06T14:30:15-0530") == RigClock(year: 2026, month: 12, day: 6, hour: 14, minute: 30, second: 15, utcOffset: -530))
        #expect(p("2026-12-06T14:30+00") == RigClock(year: 2026, month: 12, day: 6, hour: 14, minute: 30, second: 0, utcOffset: 0))
        #expect(p("2026-12-06 14:30:15+00:00") == nil)
        #expect(p("2026-12-06T14:30:15") == nil)
        #expect(p("2026-12-06T14:30:15+24:00") == nil)
        #expect(p("2026-12-06T14:30:15.+00:00") == nil)
    }

    @Test func rigctldRoundTrip() async throws {
        let (rig, mock, a) = try await make(.Icom.ic7300())
        let handler = RigctldCommandHandler(rigController: rig)
        for w in [[0x96, 0x02, 0x00, 0x00], [0x95, 0x14, 0x30]] as [[UInt8]] {
            await mock.setResponse(for: frame(a, [0x1A, 0x05, 0x00] + w), response: reply(a, [0xFB]))
        }
        await mock.setResponse(for: frame(a, [0x1A, 0x05, 0x00, 0x94, 0x20, 0x26, 0x12, 0x06]), response: reply(a, [0xFB]))
        #expect(await handler.handle(.setClock("2026-12-06T14:30:15+02:00")).returnCode == .ok)
        #expect(await handler.handle(.setClock("nonsense")).returnCode == .invalidParam)
        await mock.setResponse(for: frame(a, [0x1A, 0x05, 0x00, 0x94]), response: reply(a, [0x1A, 0x05, 0x00, 0x94, 0x20, 0x26, 0x12, 0x06]))
        await mock.setResponse(for: frame(a, [0x1A, 0x05, 0x00, 0x95]), response: reply(a, [0x1A, 0x05, 0x00, 0x95, 0x14, 0x30]))
        await mock.setResponse(for: frame(a, [0x1A, 0x05, 0x00, 0x96]), response: reply(a, [0x1A, 0x05, 0x00, 0x96, 0x02, 0x00, 0x01]))
        #expect(await handler.handle(.getClock).data == ["2026-12-06T14:30:00.000-02:00"])
    }
}
