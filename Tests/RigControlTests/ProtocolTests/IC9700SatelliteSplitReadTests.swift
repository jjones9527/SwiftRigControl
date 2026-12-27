import Foundation
import Testing
@testable import RigControl

/// The IC-9700 in satellite mode as found on the bench 2026-12-27 (USB, echo
/// on): Main 145.902920 MHz USB, Sub 435.091292 MHz LSB. `25` / `26` are
/// NAKed in satellite mode, `0F 00` / `0F 01` too.
private final class SatelliteBands: @unchecked Sendable {
    private let lock = NSLock()
    private var satellite: UInt8
    private var onSub = false
    private var hz: [UInt64] = [145_902_920, 435_091_292]
    var modes: [(code: UInt8, filter: UInt8)] = [(0x01, 0x01), (0x00, 0x01)]

    init(satellite: UInt8) { self.satellite = satellite }

    func setSubMode(_ code: UInt8, filter: UInt8) { lock.withLock { modes[1] = (code, filter) } }

    func answer(_ body: [UInt8], _ radio: EchoingCIVRadio) -> [[UInt8]]? {
        lock.withLock {
            let band = onSub ? 1 : 0
            switch (body.first, body.count) {
            case (0x03, 1): return [radio.reply([0x03] + BCDEncoding.encodeFrequency(hz[band]))]
            case (0x04, 1): return [radio.reply([0x04, modes[band].code, modes[band].filter])]
            case (0x1A, 2) where body[1] == 0x06: return [radio.reply([0x1A, 0x06, 0x00, 0x00])]
            case (0x07, 2) where body[1] == 0xD0 || body[1] == 0xD1:
                onSub = body[1] == 0xD1
                return [radio.ack]
            case (0x0F, 1): return [radio.reply([0x0F, 0x00])]
            case (0x0F, 2): return [satellite == 1 ? radio.nak : radio.ack]
            case (0x16, 2) where body[1] == 0x5A: return [radio.reply([0x16, 0x5A, satellite])]
            case (0x16, 3) where body[1] == 0x5A:
                satellite = body[2]
                return [radio.ack]
            case (0x25, _) where satellite == 1, (0x26, _) where satellite == 1: return [radio.nak]
            default: return nil
            }
        }
    }
}

/// In-session `i` / `x` on the IC-9700 in satellite mode, as Hamlib
/// `ba5c3640c` (RigctldCommandHandler+SatelliteSplitReads). Expected frames
/// and answers are rigctl `ba5c3640c` against a stateful CI-V fake
/// (2026-12-27); the printed values also match rigctl 4.7.2 on the radio.
@Suite struct IC9700SatelliteSplitReadTests {

    private let parser = RigctldCommandParser()

    private static func hex(_ bodies: [[UInt8]]) -> [String] {
        bodies.map { ([0xFE, 0xFE, 0xA2, 0xE0] + $0 + [0xFD]).map { String(format: "%02x", $0) }.joined(separator: " ") }
    }

    private func make(satellite: UInt8) async throws -> (RigctldCommandHandler, EchoingCIVRadio, SatelliteBands) {
        let radio = EchoingCIVRadio()
        let bands = SatelliteBands(satellite: satellite)
        await radio.setResponder { body, radio in bands.answer(body, radio) }
        let rig = try RigController(radio: .Icom.ic9700(civAddress: nil), transport: radio)
        try await rig.connect()
        return (RigctldCommandHandler(rigController: rig), radio, bands)
    }

    /// Runs `line` and returns its answer with the frames it sent.
    private func run(_ line: String, _ handler: RigctldCommandHandler, _ radio: EchoingCIVRadio)
        async throws -> (RigctldResponse, [String]) {
        let start = await radio.wire.count
        let response = await handler.handle(try RigctldRequest.parse(line, parser: parser))
        let sent = await radio.wire.dropFirst(start).filter(\.sent)
            .map { $0.bytes.map { String(format: "%02x", $0) }.joined(separator: " ") }
        #expect(await radio.pending.isEmpty)
        return (response, sent)
    }

    static let readSub: [[UInt8]] = [[0x16, 0x5A], [0x07, 0xD1], [0x03], [0x03]]
    static let restoreMain: [[UInt8]] = [[0x07, 0xD0], [0x03], [0x03]]

    /// The bench session: `S 1 Sub s i x t S 0 VFOA s`.
    @Test func benchSessionMatchesHamlib() async throws {
        let (handler, radio, _) = try await make(satellite: 0x00)

        let (on, onWire) = try await run("S 1 Sub", handler, radio)
        #expect(on.returnCode == .ok)
        #expect(onWire == Self.hex([[0x16, 0x5A], [0x16, 0x5A, 0x01]]))

        let (split, splitWire) = try await run("s", handler, radio)
        #expect(split.data == ["1", "Sub"])
        #expect(splitWire.isEmpty)

        let (frequency, frequencyWire) = try await run("i", handler, radio)
        #expect(frequency.data == ["435091292"])
        #expect(frequencyWire == Self.hex(Self.readSub + Self.restoreMain))

        let (mode, modeWire) = try await run("x", handler, radio)
        #expect(mode.data == ["LSB", "0"])
        #expect(modeWire == Self.hex(Self.readSub + [[0x04], [0x1A, 0x06]] + Self.restoreMain))

        let (off, offWire) = try await run("S 0 VFOA", handler, radio)
        #expect(off.returnCode == .ok)
        #expect(offWire == Self.hex([[0x16, 0x5A], [0x16, 0x5A, 0x00], [0x0F, 0x00]]))

        // Hamlib's current VFO is Main after the reads (was `0 currVFO`).
        let (after, _) = try await run("s", handler, radio)
        #expect(after.data == ["0", "Main"])
    }

    /// `S 1 Sub x x`: `LSB 0`, then `LSB 2400` from Hamlib's cached Sub width.
    @Test func secondSplitModeReadPrintsTheCachedWidth() async throws {
        let (handler, radio, _) = try await make(satellite: 0x00)
        #expect(try await run("S 1 Sub", handler, radio).0.returnCode == .ok)
        #expect(try await run("x", handler, radio).0.data == ["LSB", "0"])
        #expect(try await run("x", handler, radio).0.data == ["LSB", "2400"])
        #expect(try await run("i", handler, radio).0.data == ["435091292"])
    }

    /// FM on the Sub band: the width comes from the filter byte.
    @Test(arguments: [(UInt8(0x01), "15000"), (0x02, "10000"), (0x03, "7000")])
    func fmWidthFollowsTheFilter(_ filter: (UInt8, String)) async throws {
        let (handler, radio, bands) = try await make(satellite: 0x00)
        bands.setSubMode(0x05, filter: filter.0)
        #expect(try await run("S 1 Sub", handler, radio).0.returnCode == .ok)
        let (mode, wire) = try await run("x", handler, radio)
        #expect(mode.data.last == filter.1)
        #expect(wire == Self.hex(Self.readSub + [[0x04], [0x1A, 0x06]] + Self.restoreMain))
    }

    /// Satellite mode already on at connect, cached split read off: `s`
    /// `0 Sub`, then `i` 0 and `x` empty with nothing sent, as before.
    @Test func coldSessionAnswersFromTheSplitCache() async throws {
        let (handler, radio, _) = try await make(satellite: 0x01)
        #expect(try await run("s", handler, radio).0.data == ["0", "Sub"])
        let (frequency, frequencyWire) = try await run("i", handler, radio)
        #expect(frequency.data == ["0"])
        #expect(frequencyWire.isEmpty)
        let (mode, modeWire) = try await run("x", handler, radio)
        #expect(mode.data == ["", "0"])
        #expect(modeWire.isEmpty)
    }

    /// Nothing in the read path keys the transmitter or writes the radio.
    @Test func readsSendNoWrites() async throws {
        let (handler, radio, _) = try await make(satellite: 0x00)
        #expect(try await run("S 1 Sub", handler, radio).0.returnCode == .ok)
        let (_, frequencyWire) = try await run("i", handler, radio)
        let (_, modeWire) = try await run("x", handler, radio)
        let sent = Set(frequencyWire + modeWire)
        let allowed = Set(Self.hex(Self.readSub + [[0x04], [0x1A, 0x06]] + Self.restoreMain))
        #expect(sent.isSubset(of: allowed))
        // No `1C` (PTT), `05` (frequency) or `06` (mode) command byte.
        let commands = Set(sent.map { $0.split(separator: " ")[4] })
        #expect(commands.isDisjoint(with: ["1c", "05", "06"]))
    }
}
