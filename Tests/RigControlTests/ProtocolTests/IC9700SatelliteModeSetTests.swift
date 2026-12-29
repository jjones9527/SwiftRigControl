import Foundation
import Testing
@testable import RigControl

/// An IC-9700 with both bands' state, as the 2026-12-28 rigctl measurement
/// fake: Main 145.902920 MHz USB, Sub 435.091292 MHz LSB, DSP width index 28
/// (2400 Hz). `25` / `26` are NAKed in satellite mode, as on the bench
/// (2026-12-27).
private final class SatelliteRadioState: @unchecked Sendable {
    private let lock = NSLock()
    private var satellite: UInt8
    private var onSub = false
    private(set) var hz: [UInt64] = [145_902_920, 435_091_292]
    private(set) var modes: [(code: UInt8, filter: UInt8, data: UInt8)] = [(0x01, 0x01, 0x00), (0x00, 0x01, 0x00)]

    init(satellite: UInt8) { self.satellite = satellite }

    func setMode(band: Int, code: UInt8, filter: UInt8) { lock.withLock { modes[band] = (code, filter, 0x00) } }
    var sub: (hz: UInt64, code: UInt8, data: UInt8) { lock.withLock { (hz[1], modes[1].code, modes[1].data) } }
    var main: (hz: UInt64, code: UInt8) { lock.withLock { (hz[0], modes[0].code) } }

    func answer(_ body: [UInt8], _ radio: EchoingCIVRadio) -> [[UInt8]]? {
        lock.withLock {
            let band = onSub ? 1 : 0
            switch (body.first, body.count) {
            case (0x03, 1): return [radio.reply([0x03] + BCDEncoding.encodeFrequency(hz[band]))]
            case (0x05, 6):
                hz[band] = (try? BCDEncoding.decodeFrequency(Array(body.dropFirst()))) ?? hz[band]
                return [radio.ack]
            case (0x04, 1): return [radio.reply([0x04, modes[band].code, modes[band].filter])]
            case (0x06, _):
                modes[band].code = body[1]
                if body.count > 2 { modes[band].filter = body[2] }
                return [radio.ack]
            case (0x1A, 2) where body[1] == 0x03: return [radio.reply([0x1A, 0x03, 0x28])]
            case (0x1A, 3) where body[1] == 0x03: return [radio.ack]
            case (0x1A, 2) where body[1] == 0x06:
                return [radio.reply([0x1A, 0x06, modes[band].data, modes[band].data == 0 ? 0 : modes[band].filter])]
            case (0x1A, 4) where body[1] == 0x06:
                modes[band].data = body[2]
                return [radio.ack]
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

/// The IC-9700's mode set on B / Sub in satellite mode and the bridge's `I` /
/// `X` there, as Hamlib `ba5c3640c` (IcomCIVProtocol+SatelliteModeMode,
/// IcomCIVProtocol+SatelliteSplitWrite). Expected frames are rigctl's against
/// a stateful CI-V fake (2026-12-28), less the divergences those files name.
/// Mock-tested only; nothing here keys the transmitter.
@Suite struct IC9700SatelliteModeSetTests {

    private let parser = RigctldCommandParser()

    private func make(satellite: UInt8) async throws
        -> (RigController, IcomCIVProtocol, RigctldCommandHandler, EchoingCIVRadio, SatelliteRadioState) {
        let radio = EchoingCIVRadio()
        let state = SatelliteRadioState(satellite: satellite)
        await radio.setResponder { body, radio in state.answer(body, radio) }
        let rig = try RigController(radio: .Icom.ic9700(civAddress: nil), transport: radio)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        return (rig, proto, RigctldCommandHandler(rigController: rig), radio, state)
    }

    private static func hex(_ bodies: [[UInt8]]) -> [String] {
        bodies.map { ([0xFE, 0xFE, 0xA2, 0xE0] + $0 + [0xFD]).map { String(format: "%02x", $0) }.joined(separator: " ") }
    }

    /// The frames `body` sends.
    private func sent(_ radio: EchoingCIVRadio, _ body: () async throws -> Void) async throws -> [String] {
        let start = await radio.wire.count
        try await body()
        let frames = await radio.wire.dropFirst(start).filter(\.sent)
            .map { $0.bytes.map { String(format: "%02x", $0) }.joined(separator: " ") }
        #expect(await radio.pending.isEmpty)
        return frames
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: parser))
    }

    static let reads: [[UInt8]] = [[0x04], [0x1A, 0x03], [0x1A, 0x06]]

    // MARK: - Library mode set

    /// VFO B: `07 D1`, the reads, `06 01`, `1A 03 28`, `1A 06 00 00`, then
    /// Main again. Until 2026-12-28 refused with nothing sent.
    @Test func vfoBSetsTheSubBandAsHamlib() async throws {
        let (rig, _, _, radio, state) = try await make(satellite: 0x01)
        let frames = try await sent(radio) { try await rig.setMode(.usb, vfo: .b) }
        #expect(frames == Self.hex([[0x07, 0xD1]] + Self.reads
            + [[0x06, 0x01], [0x1A, 0x03, 0x28], [0x1A, 0x06, 0x00, 0x00], [0x07, 0xD0]]))
        #expect(state.sub.code == 0x01)
        #expect(state.main.code == 0x01)
    }

    /// `.sub`, CW at the normal passband (500 Hz, `1A 03 09`); DATA-USB with
    /// an explicit 2400 Hz (FIL2, `1A 06 01 01`).
    @Test func subBandModesFollowTheHamlibPassbandRule() async throws {
        let (rig, proto, _, radio, state) = try await make(satellite: 0x01)
        let cw = try await sent(radio) { try await rig.setMode(.cw, vfo: .sub) }
        #expect(cw == Self.hex([[0x07, 0xD1]] + Self.reads
            + [[0x06, 0x03], [0x1A, 0x03, 0x09], [0x1A, 0x06, 0x00, 0x00], [0x07, 0xD0]]))
        let data = try await sent(radio) { try await proto.setMode(.dataUSB, passband: 2400, vfo: .b) }
        // From CW: no `1A 06` read (`icom.c:2899-2925`); the width read
        // (2400) equals the passband, so no second `1A 03`.
        #expect(data == Self.hex([[0x07, 0xD1], [0x04], [0x1A, 0x03]]
            + [[0x06, 0x01, 0x02], [0x1A, 0x03, 0x28], [0x1A, 0x06, 0x01, 0x01], [0x07, 0xD0]]))
        #expect(state.sub.code == 0x01 && state.sub.data == 0x01)
    }

    /// From FM the IC-9700 reads no width (`icom.c:2806-2811`).
    @Test func fromFMNoWidthIsRead() async throws {
        let (rig, _, _, radio, state) = try await make(satellite: 0x01)
        state.setMode(band: 1, code: 0x05, filter: 0x01)
        let frames = try await sent(radio) { try await rig.setMode(.usb, vfo: .b) }
        #expect(frames == Self.hex([[0x07, 0xD1], [0x04], [0x1A, 0x06],
                                    [0x06, 0x01], [0x1A, 0x03, 0x28], [0x1A, 0x06, 0x00, 0x00], [0x07, 0xD0]]))
    }

    /// VFO A while B (Sub) is current: Main, then Sub again. Until 2026-12-28
    /// refused.
    @Test func vfoAAfterVFOBSetsMain() async throws {
        let (rig, proto, _, radio, state) = try await make(satellite: 0x01)
        try await proto.selectVFO(.b)
        let frames = try await sent(radio) { try await rig.setMode(.lsb, vfo: .a) }
        #expect(frames == Self.hex([[0x07, 0xD0]] + Self.reads
            + [[0x06, 0x00], [0x1A, 0x03, 0x28], [0x1A, 0x06, 0x00, 0x00], [0x07, 0xD1]]))
        #expect(state.main.code == 0x00)
    }

    /// Main in satellite mode keeps its bytes (VFO A's `26 00` is pinned in
    /// IC9700SatelliteModeTests; outside satellite mode every verified
    /// radio's mode set is pinned in IcomVerifiedModeSetPinTests).
    @Test func mainKeepsItsBytes() async throws {
        let (rig, _, _, radio, _) = try await make(satellite: 0x01)
        let main = try await sent(radio) { try await rig.setMode(.fm, vfo: .main) }
        #expect(main == Self.hex([[0x07, 0xD0], [0x06, 0x05], [0x1A, 0x06, 0x00, 0x00]]))
    }

    // MARK: - Bridge `M`

    /// `V VFOB` then `M USB 0`: no select or restore (Hamlib's current VFO),
    /// as measured, without Hamlib's `26 00` pair. Until 2026-12-28 `RPRT -11`.
    @Test func bridgeModeOnTheCurrentSubBand() async throws {
        let (_, _, handler, radio, state) = try await make(satellite: 0x01)
        #expect(try await run("V VFOB", handler).returnCode == .ok)
        var answer: RigctldResponse?
        let frames = try await sent(radio) { answer = try await run("M USB 0", handler) }
        #expect(answer?.returnCode == .ok)
        #expect(frames == Self.hex(Self.reads + [[0x06, 0x01], [0x1A, 0x03, 0x28], [0x1A, 0x06, 0x00, 0x00]]))
        #expect(state.sub.code == 0x01)
    }

    // MARK: - Bridge `I` / `X` with the cached split on

    static let selectSub: [[UInt8]] = [[0x16, 0x5A], [0x07, 0xD1], [0x03], [0x03]]
    static let restoreMain: [[UInt8]] = [[0x07, 0xD0], [0x03], [0x03]]
    static let defaultVFO: [[UInt8]] = [[0x07, 0xD0], [0x03], [0x03], [0x07, 0xD0], [0x03], [0x03]]

    /// `S 1 Sub I 435000000 S 0 VFOA s`, as measured: Hamlib's current VFO
    /// is unknown, so its default first; Main afterwards.
    @Test func splitFrequencyWritesTheSubBand() async throws {
        let (_, _, handler, radio, state) = try await make(satellite: 0x00)
        #expect(try await run("S 1 Sub", handler).returnCode == .ok)
        var answer: RigctldResponse?
        let frames = try await sent(radio) { answer = try await run("I 435000000", handler) }
        #expect(answer?.returnCode == .ok)
        #expect(frames == Self.hex(Self.defaultVFO + Self.selectSub
            + [[0x05, 0x00, 0x00, 0x00, 0x35, 0x04], [0x03], [0x03]] + Self.restoreMain))
        #expect(state.sub.hz == 435_000_000)
        #expect(state.main.hz == 145_902_920)
        #expect(try await run("S 0 VFOA", handler).returnCode == .ok)
        #expect(try await run("s", handler).data == ["0", "Main"])
    }

    /// After `V VFOA` the current VFO is known: no default selects.
    @Test func splitFrequencyAfterVFOA() async throws {
        let (_, _, handler, radio, _) = try await make(satellite: 0x00)
        #expect(try await run("V VFOA", handler).returnCode == .ok)
        #expect(try await run("S 1 Sub", handler).returnCode == .ok)
        let frames = try await sent(radio) { _ = try await run("I 435000000", handler) }
        #expect(frames == Self.hex(Self.selectSub
            + [[0x05, 0x00, 0x00, 0x00, 0x35, 0x04], [0x03], [0x03]] + Self.restoreMain))
    }

    /// `S 1 Sub X USB 0`, then `X CW 500`, as measured (each with its reads).
    @Test func splitModeWritesTheSubBand() async throws {
        let (_, _, handler, radio, state) = try await make(satellite: 0x00)
        #expect(try await run("S 1 Sub", handler).returnCode == .ok)
        var answers: [RigctldResponse] = []
        let usb = try await sent(radio) { answers.append(try await run("X USB 0", handler)) }
        #expect(usb == Self.hex(Self.selectSub + Self.reads
            + [[0x06, 0x01], [0x1A, 0x03, 0x28], [0x1A, 0x06, 0x00, 0x00]] + Self.restoreMain))
        let cw = try await sent(radio) { answers.append(try await run("X CW 500", handler)) }
        #expect(answers.map(\.returnCode) == [.ok, .ok])
        #expect(cw == Self.hex(Self.selectSub + Self.reads
            + [[0x06, 0x03, 0x02], [0x1A, 0x03, 0x09], [0x1A, 0x06, 0x00, 0x00], [0x1A, 0x03, 0x09]]
            + Self.restoreMain))
        #expect(state.sub.code == 0x03)
        #expect(state.main.code == 0x01)
        #expect(try await run("S 0 VFOA", handler).returnCode == .ok)
        #expect(try await run("s", handler).data == ["0", "Main"])
    }

    /// With the cached split off (satellite mode on at connect, no `S`),
    /// `I` / `X` still answer `RPRT -1` with nothing sent.
    @Test(arguments: ["I 435000000", "X USB 0"])
    func splitWritesWithTheCachedSplitOffFail(line: String) async throws {
        let (_, _, handler, radio, _) = try await make(satellite: 0x01)
        var answer: RigctldResponse?
        let frames = try await sent(radio) { answer = try await run(line, handler) }
        #expect(answer?.returnCode == .invalidParam)
        #expect(frames.isEmpty)
    }

    /// Nothing in these paths keys the transmitter.
    @Test func noPTTFrames() async throws {
        let (rig, _, handler, radio, _) = try await make(satellite: 0x00)
        let frames = try await sent(radio) {
            _ = try await run("S 1 Sub", handler)
            _ = try await run("I 435000000", handler)
            _ = try await run("X USB 0", handler)
            try await rig.setMode(.lsb, vfo: .b)
        }
        #expect(!frames.contains { $0.split(separator: " ")[4] == "1c" })
    }
}
