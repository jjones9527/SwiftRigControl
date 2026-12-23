import Foundation
import Testing
@testable import RigControl

/// The Icom memory-channel API after the 2026-12-10 bench finding: the
/// `1A 00` layout used through v1.4.1 never matched a real radio (the IC-7600
/// refused the write, the IC-9700 NAKed the read, the IC-7100 did not answer).
///
/// - IC-7600: `1A 00` in the manual's layout (p. 159), decoded from the bench
///   read of channel 1.
/// - IC-7100 / IC-9700: Hamlib's emulation (`src/mem.c`): `08 <ch>`, `07`,
///   `09` to write, `08 <ch>`, `08`, read, `07` to read, `08 <ch>`, `08`,
///   `0B`, `07` to clear, against a model radio that echoes like the bench
///   radios.
@Suite struct IcomMemoryChannelTests {

    private static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    // MARK: - IC-7600 (1A 00)

    private func ic7600() async throws -> (IcomCIVProtocol, MockSerialTransport) {
        let rig = try RigController(radio: .Icom.ic7600(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        #expect(await proto.civAddress == 0x7A)
        return (proto, mock)
    }

    /// The bench read of channel 1 (2026-12-10), answer bytes as captured.
    static let channel1Query: [UInt8] = [0xFE, 0xFE, 0x7A, 0xE0, 0x1A, 0x00, 0x00, 0x01, 0xFD]
    static let channel1Reply: [UInt8] = [
        0xFE, 0xFE, 0xE0, 0x7A, 0x1A, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x09, 0x53, 0x00, 0x05, 0x01,
        0x00, 0x00, 0x08, 0x85, 0x00, 0x08, 0x85, 0x56, 0x45, 0x33, 0x4F, 0x52, 0x46, 0x20, 0x52, 0x78,
        0x20, 0xFD,
    ]

    @Test func ic7600DecodesTheBenchRecord() async throws {
        let (proto, mock) = try await ic7600()
        await mock.setResponse(for: Data(Self.channel1Query), response: Data(Self.channel1Reply))

        let channel = try await proto.getMemoryChannel(1)

        #expect(await mock.recordedWrites == [Data(Self.channel1Query)])
        #expect(channel.number == 1)
        #expect(channel.frequency == 53_090_000)
        #expect(channel.mode == .fm)
        #expect(channel.name == "VE3ORF Rx")
        #expect(channel.filterSelection == 1)
        #expect(channel.dataMode == nil)
        // Tone type 0: the stored 88.5 Hz tones are not in use.
        #expect(channel.toneFrequency == nil)
        #expect(channel.toneSqelchFrequency == nil)
    }

    /// Reading the bench channel and writing it back sends the record the
    /// radio gave; numbers outside 0...101 (p. 159) are refused before I/O.
    @Test func ic7600BenchRecordRoundTripsAndChannelRangeIsTheManuals() async throws {
        let (proto, mock) = try await ic7600()
        await mock.setResponse(for: Data(Self.channel1Query), response: Data(Self.channel1Reply))
        let channel = try await proto.getMemoryChannel(1)
        let written = try await proto.memoryContentRecord(channel, layout: .ic7600)
        #expect(written == Array(Self.channel1Reply[6..<(6 + 27)]))

        await mock.reset()
        await #expect(throws: RigError.invalidParameter("IC-7600 memory channels are 0...101")) {
            _ = try await proto.getMemoryChannel(102)
        }
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// Channel 99 on the bench: `1A 00 00 99 FF`.
    @Test func ic7600BlankChannelIsCommandFailed() async throws {
        let (proto, mock) = try await ic7600()
        await mock.setResponse(for: Data([0xFE, 0xFE, 0x7A, 0xE0, 0x1A, 0x00, 0x00, 0x99, 0xFD]),
                               response: Data([0xFE, 0xFE, 0xE0, 0x7A, 0x1A, 0x00, 0x00, 0x99, 0xFF, 0xFD]))
        let error = await #expect(throws: RigError.self) { _ = try await proto.getMemoryChannel(99) }
        guard case .commandFailed(let message)? = error else { Issue.record("\(String(describing: error))"); return }
        #expect(message.contains("empty"))
    }

    @Test func ic7600ReplyForAnotherChannelOrTruncatedIsInvalid() async throws {
        let (proto, mock) = try await ic7600()
        var other = Self.channel1Reply
        other[7] = 0x02
        await mock.setResponse(for: Data(Self.channel1Query), response: Data(other))
        await #expect(throws: RigError.invalidResponse) { _ = try await proto.getMemoryChannel(1) }

        let truncated = Array(Self.channel1Reply.prefix(20)) + [0xFD]
        await mock.setResponse(for: Data(Self.channel1Query), response: Data(truncated))
        await #expect(throws: RigError.invalidResponse) { _ = try await proto.getMemoryChannel(1) }
    }

    /// The hardware check's write: channel 99, 14.074 MHz USB.
    static let ft8Write: [UInt8] = [
        0xFE, 0xFE, 0x7A, 0xE0, 0x1A, 0x00,
        0x00, 0x99,                     // channel
        0x00,                           // no select memory
        0x00, 0x40, 0x07, 0x14, 0x00,   // 14.074000 MHz
        0x01, 0x01,                     // USB, FIL1
        0x00,                           // DATA off, tone off
        0x00, 0x08, 0x85,               // repeater tone 88.5 Hz
        0x00, 0x08, 0x85,               // tone squelch 88.5 Hz
    ] + [UInt8](repeating: 0x20, count: 10) + [0xFD]

    @Test func ic7600WritesTheManualRecord() async throws {
        let (proto, mock) = try await ic7600()
        await mock.setResponse(for: Data(Self.ft8Write), response: Data([0xFE, 0xFE, 0xE0, 0x7A, 0xFB, 0xFD]))
        try await proto.setMemoryChannel(MemoryChannel(number: 99, frequency: 14_074_000, mode: .usb))
        #expect(await mock.recordedWrites == [Data(Self.ft8Write)])

        await mock.setResponse(for: Data(Self.ft8Write), response: Data([0xFE, 0xFE, 0xE0, 0x7A, 0xFA, 0xFD]))
        let error = await #expect(throws: RigError.self) {
            try await proto.setMemoryChannel(MemoryChannel(number: 99, frequency: 14_074_000, mode: .usb))
        }
        guard case .commandFailed? = error else { Issue.record("\(String(describing: error))"); return }
    }

    @Test func ic7600RecordCarriesDataToneAndNameAndRoundTrips() async throws {
        let (proto, _) = try await ic7600()
        let channel = MemoryChannel(number: 12, frequency: 50_313_000, mode: .dataUSB, name: "6m FT8",
                                    toneSqelchFrequency: 100.0, filterSelection: 2)
        let record = try await proto.memoryContentRecord(channel, layout: .ic7600)
        #expect(record.count == IcomMemoryContentLayout.ic7600.recordLength)
        #expect(Self.hex(Array(record[0...16])) == "00 12 00 00 30 31 50 00 01 02 12 00 08 85 00 10 00")
        #expect(String(decoding: record[17...], as: UTF8.self) == "6m FT8    ")

        let decoded = try await proto.decodeMemoryContentRecord(record, number: 12, layout: .ic7600)
        #expect(decoded.frequency == 50_313_000)
        #expect(decoded.mode == .dataUSB)
        #expect(decoded.dataMode == true)
        #expect(decoded.filterSelection == 2)
        #expect(decoded.toneSqelchFrequency == 100.0)
        #expect(decoded.toneFrequency == nil)
        #expect(decoded.name == "6m FT8")
    }

    @Test func ic7600RefusesFieldsTheRecordHasNoRoomFor() async throws {
        let (proto, mock) = try await ic7600()
        let offset = MemoryChannel(number: 5, frequency: 29_620_000, mode: .fm, duplexOffset: -100_000)
        let error = await #expect(throws: RigError.self) { try await proto.setMemoryChannel(offset) }
        guard case .unsupportedOperation? = error else { Issue.record("\(String(describing: error))"); return }

        let longName = MemoryChannel(number: 5, frequency: 14_074_000, mode: .usb, name: "Eleven char")
        await #expect(throws: RigError.invalidParameter("IC-7600 memory names are up to 10 printable ASCII characters")) {
            try await proto.setMemoryChannel(longName)
        }
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// Clear is the manual's front-panel procedure over CI-V: select the
    /// channel, memory mode, `0B`, back to VFO mode.
    @Test func ic7600ClearSelectsClearsAndReturnsToVFOMode() async throws {
        let (proto, mock) = try await ic7600()
        let ack = Data([0xFE, 0xFE, 0xE0, 0x7A, 0xFB, 0xFD])
        await mock.setChunkedResponse([ack, ack, ack, ack])
        try await proto.clearMemoryChannel(99)
        #expect(await mock.recordedWrites.map { Self.hex([UInt8]($0)) } == [
            "fe fe 7a e0 08 00 99 fd",
            "fe fe 7a e0 08 fd",
            "fe fe 7a e0 0b fd",
            "fe fe 7a e0 07 fd",
        ])
    }

    @Test func refusedClearStillReturnsToVFOMode() async throws {
        let (proto, mock) = try await ic7600()
        let ack = Data([0xFE, 0xFE, 0xE0, 0x7A, 0xFB, 0xFD])
        let nak = Data([0xFE, 0xFE, 0xE0, 0x7A, 0xFA, 0xFD])
        await mock.setChunkedResponse([ack, ack, nak, ack])
        await #expect(throws: RigError.self) { try await proto.clearMemoryChannel(42) }
        #expect(await mock.recordedWrites.last == Data([0xFE, 0xFE, 0x7A, 0xE0, 0x07, 0xFD]))
    }

    // MARK: - IC-7100 (through the VFO, echoing)

    private static func ic7100() async throws -> (RigController, EchoingCIVRadio, MemoryRadioModel) {
        let radio = EchoingCIVRadio(address: 0x88)
        let model = MemoryRadioModel(vfoHz: 7_074_000, vfoMode: CIVFrame.ModeCode.lsb)
        await radio.setResponder { body, radio in model.answer(body, radio) }
        let rig = try RigController(radio: .Icom.ic7100(civAddress: nil), transport: radio)
        try await rig.connect()
        return (rig, radio, model)
    }

    private static func sent(_ radio: EchoingCIVRadio, from start: Int) async -> [String] {
        await radio.wire.dropFirst(start).filter(\.sent).map { hex($0.bytes) }
    }

    @Test func ic7100WritesThroughTheVFOAndPutsTheVFOBack() async throws {
        let (rig, radio, model) = try await Self.ic7100()
        let start = await radio.wire.count

        try await rig.setMemoryChannel(MemoryChannel(number: 99, frequency: 14_074_000, mode: .usb))

        #expect(await Self.sent(radio, from: start) == [
            "fe fe 88 e0 08 00 99 fd",           // select channel 99
            "fe fe 88 e0 07 fd",                 // VFO mode
            "fe fe 88 e0 03 fd",                 // save frequency
            "fe fe 88 e0 04 fd",                 // save mode
            "fe fe 88 e0 1a 06 fd",              //   and DATA flag
            "fe fe 88 e0 06 01 fd",              // USB
            "fe fe 88 e0 1a 06 00 00 fd",        //   DATA off
            "fe fe 88 e0 05 00 40 07 14 00 fd",  // 14.074 MHz
            "fe fe 88 e0 09 fd",                 // VFO to memory
            "fe fe 88 e0 06 00 fd",              // back to LSB
            "fe fe 88 e0 1a 06 00 00 fd",
            "fe fe 88 e0 05 00 40 07 07 00 fd",  // back to 7.074 MHz
        ])
        #expect(model.memory(99)?.hz == 14_074_000)
        #expect(model.memory(99)?.mode == CIVFrame.ModeCode.usb)
        #expect(model.vfo.hz == 7_074_000)
        #expect(model.vfo.mode == CIVFrame.ModeCode.lsb)
        #expect(model.inMemoryMode == false)
        #expect(await radio.pending.isEmpty)
    }

    /// Storing what the VFO already holds sends no tuning at all.
    @Test func storeCurrentToMemorySendsOnlySelectSaveAndWrite() async throws {
        let (rig, radio, model) = try await Self.ic7100()
        _ = try await rig.frequency(vfo: .a, cached: false)
        let start = await radio.wire.count

        try await rig.storeCurrentToMemory(7)

        let sent = await Self.sent(radio, from: start)
        #expect(sent.suffix(6) == [
            "fe fe 88 e0 08 00 07 fd", "fe fe 88 e0 07 fd",
            "fe fe 88 e0 03 fd", "fe fe 88 e0 04 fd", "fe fe 88 e0 1a 06 fd",
            "fe fe 88 e0 09 fd",
        ])
        #expect(model.memory(7)?.hz == 7_074_000)
    }

    @Test func ic7100WriteReadClearRoundTrip() async throws {
        let (rig, radio, model) = try await Self.ic7100()
        try await rig.setMemoryChannel(MemoryChannel(number: 99, frequency: 14_074_000, mode: .dataUSB))
        let start = await radio.wire.count

        let channel = try await rig.getMemoryChannel(99)

        #expect(channel.frequency == 14_074_000)
        #expect(channel.mode == .dataUSB)
        #expect(await Self.sent(radio, from: start) == [
            "fe fe 88 e0 08 00 99 fd", "fe fe 88 e0 08 fd",
            "fe fe 88 e0 03 fd", "fe fe 88 e0 04 fd", "fe fe 88 e0 1a 06 fd",
            "fe fe 88 e0 07 fd",
        ])
        #expect(model.inMemoryMode == false)

        try await rig.clearMemoryChannel(99)
        #expect(model.memory(99) == nil)
        let error = await #expect(throws: RigError.self) { _ = try await rig.getMemoryChannel(99) }
        guard case .commandFailed(let message)? = error else { Issue.record("\(String(describing: error))"); return }
        #expect(message.contains("empty"))
        #expect(model.inMemoryMode == false, "A blank read still returns to VFO mode")
        #expect(await radio.pending.isEmpty)
    }

    /// `recallMemoryChannel` reads the channel and tunes the VFO to it.
    @Test func recallTunesTheVFOToTheChannel() async throws {
        let (rig, _, model) = try await Self.ic7100()
        try await rig.setMemoryChannel(MemoryChannel(number: 3, frequency: 21_074_000, mode: .usb))
        try await rig.recallMemoryChannel(3)
        #expect(model.vfo.hz == 21_074_000)
        #expect(model.vfo.mode == CIVFrame.ModeCode.usb)
    }

    @Test func throughTheVFOOnlyFrequencyAndModeAreStored() async throws {
        let (rig, radio, _) = try await Self.ic7100()
        let start = await radio.wire.count
        let named = MemoryChannel(number: 5, frequency: 14_074_000, mode: .usb, name: "FT8")
        let error = await #expect(throws: RigError.self) { try await rig.setMemoryChannel(named) }
        guard case .unsupportedOperation(let message)? = error else {
            Issue.record("\(String(describing: error))"); return
        }
        #expect(message.contains("name"))
        #expect(await Self.sent(radio, from: start).isEmpty)
    }

    /// A refused `09` still puts the VFO back.
    @Test func refusedMemoryWriteRestoresTheVFO() async throws {
        let (rig, _, model) = try await Self.ic7100()
        model.refuseMemoryWrite = true
        await #expect(throws: RigError.self) {
            try await rig.setMemoryChannel(MemoryChannel(number: 99, frequency: 14_074_000, mode: .usb))
        }
        #expect(model.vfo.hz == 7_074_000)
        #expect(model.vfo.mode == CIVFrame.ModeCode.lsb)
        #expect(model.memory(99) == nil)
    }

    // MARK: - IC-9700 (selected band, echoing)

    @Test func ic9700WritesTheSelectedBandThrough25And26() async throws {
        let radio = EchoingCIVRadio()
        let bands = IC9700BandsModel()
        let memories = IC9700Memories()
        await radio.setResponder { body, radio in memories.answer(body, radio, bands) ?? bands.answer(body, radio) }
        let rig = try RigController(radio: .Icom.ic9700(civAddress: nil), transport: radio)
        try await rig.connect()
        let start = await radio.wire.count

        try await rig.setMemoryChannel(MemoryChannel(number: 99, frequency: 440_000_000, mode: .fm))

        let sent = await Self.sent(radio, from: start)
        #expect(sent == [
            "fe fe a2 e0 08 00 99 fd",
            "fe fe a2 e0 07 fd",
            "fe fe a2 e0 25 00 fd",                  // save: the selected band's VFO
            "fe fe a2 e0 26 00 fd",
            "fe fe a2 e0 26 00 fd",                  // FM, keeping the filter
            "fe fe a2 e0 26 00 05 00 01 fd",
            "fe fe a2 e0 25 00 00 00 00 40 04 fd",   // 440.000 MHz
            "fe fe a2 e0 09 fd",
            "fe fe a2 e0 26 00 fd",                  // back to D-STAR
            "fe fe a2 e0 26 00 17 00 01 fd",
            "fe fe a2 e0 25 00 00 00 10 44 04 fd",   // back to 444.100 MHz
        ])
        #expect(memories.stored == [99: 440_000_000])
        #expect(bands.mainSelectedHz == 444_100_000)
        #expect(bands.subSelectedHz == 145_030_000, "The Sub band was touched")
        #expect(await radio.pending.isEmpty)
    }

    // MARK: - Unsupported radios

    /// The IC-R6 has no CI-V memory list (Hamlib RIG_CHAN_END), no FROM_VFO
    /// and no MCL: all three refuse before sending.
    @Test func radioWithoutMemoryOperationsRefusesBeforeSending() async throws {
        let rig = try RigController(radio: .Icom.icR6(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        let channel = MemoryChannel(number: 1, frequency: 145_000_000, mode: .fm)
        let errors = [
            await #expect(throws: RigError.self) { try await proto.setMemoryChannel(channel) },
            await #expect(throws: RigError.self) { _ = try await proto.getMemoryChannel(1) },
            await #expect(throws: RigError.self) { try await proto.clearMemoryChannel(1) },
        ]
        for error in errors {
            guard case .unsupportedOperation? = error else { Issue.record("\(String(describing: error))"); continue }
        }
        #expect(await mock.recordedWrites.isEmpty)
    }
}

// MARK: - Model radios

/// A single-VFO Icom with memories, as the library sees an IC-7100: `08 <ch>`
/// moves the cursor, `08` / `07` switch memory / VFO mode, `03`-`06` and
/// `1A 06` act on the VFO or (in memory mode) the selected channel, `09`
/// writes the VFO to the cursor, `0B` clears it in memory mode. A blank
/// channel answers `03` with `FF` (Hamlib `icom.c:1809-1813`).
final class MemoryRadioModel: @unchecked Sendable {
    struct State: Equatable { var hz: UInt64; var mode: UInt8; var data: UInt8 = 0 }

    private let lock = NSLock()
    private var vfoState: State
    private var memories: [Int: State] = [:]
    private var cursor = 1
    private var memoryMode = false
    private var refusesWrite = false

    init(vfoHz: UInt64, vfoMode: UInt8) { vfoState = State(hz: vfoHz, mode: vfoMode) }

    var vfo: State { lock.withLock { vfoState } }
    var inMemoryMode: Bool { lock.withLock { memoryMode } }
    var refuseMemoryWrite: Bool {
        get { lock.withLock { refusesWrite } }
        set { lock.withLock { refusesWrite = newValue } }
    }
    func memory(_ number: Int) -> State? { lock.withLock { memories[number] } }

    func answer(_ body: [UInt8], _ radio: EchoingCIVRadio) -> [[UInt8]]? {
        lock.withLock {
            let shown: State? = memoryMode ? memories[cursor] : vfoState
            switch (body.first, body.count) {
            case (0x08, 3):
                cursor = (try? IcomCIVProtocol.decodeBCD(Array(body[1...2]))) ?? 0
                return [radio.ack]
            case (0x08, 1):
                memoryMode = true
                return [radio.ack]
            case (0x07, 1), (0x07, 2):  // VFO mode; `07 00` / `07 01` pick VFO A / B
                memoryMode = false
                return [radio.ack]
            case (0x03, 1):
                guard let shown else { return [radio.reply([0x03, 0xFF])] }
                return [radio.reply([0x03] + BCDEncoding.encodeFrequency(shown.hz))]
            case (0x04, 1):
                guard let shown else { return [radio.nak] }
                return [radio.reply([0x04, shown.mode, 0x01])]
            case (0x1A, 2) where body[1] == 0x06:
                guard let shown else { return [radio.nak] }
                return [radio.reply([0x1A, 0x06, shown.data, shown.data == 0 ? 0x00 : 0x01])]
            case (0x05, 6) where !memoryMode:
                vfoState.hz = (try? BCDEncoding.decodeFrequency(Array(body.dropFirst()))) ?? 0
                return [radio.ack]
            case (0x06, _) where !memoryMode && body.count >= 2:
                vfoState.mode = body[1]
                return [radio.ack]
            case (0x1A, 4) where body[1] == 0x06 && !memoryMode:
                vfoState.data = body[2]
                return [radio.ack]
            case (0x09, 1):
                if refusesWrite { return [radio.nak] }
                memories[cursor] = vfoState
                return [radio.ack]
            case (0x0B, 1) where memoryMode:
                memories[cursor] = nil
                return [radio.ack]
            default:
                return [radio.nak]
            }
        }
    }
}

/// The memory side of an IC-9700 on top of ``IC9700BandsModel``: `09`
/// stores the selected band's selected VFO.
final class IC9700Memories: @unchecked Sendable {
    private let lock = NSLock()
    private var cursor = 1
    private var memories: [Int: UInt64] = [:]

    var stored: [Int: UInt64] { lock.withLock { memories } }

    func answer(_ body: [UInt8], _ radio: EchoingCIVRadio, _ bands: IC9700BandsModel) -> [[UInt8]]? {
        lock.withLock {
            switch (body.first, body.count) {
            case (0x08, 3):
                cursor = (try? IcomCIVProtocol.decodeBCD(Array(body[1...2]))) ?? 0
                return [radio.ack]
            case (0x07, 1):
                return [radio.ack]
            case (0x09, 1):
                memories[cursor] = bands.mainSelectedHz
                return [radio.ack]
            default:
                return nil
            }
        }
    }
}
