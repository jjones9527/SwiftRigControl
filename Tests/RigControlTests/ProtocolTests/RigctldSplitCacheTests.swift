import Foundation
import Testing
@testable import RigControl

/// `i` / `x` with the cached split off (RigctldCommandHandler+SplitCache):
/// Hamlib `ba5c3640c` answers `0` and an empty mode with width `0`
/// (`rig.c:5634-5643`, `6080-6090`). Measured with rigctld against the
/// dummy, simic7100, simic7600, simts590, simftdx101 and simft991: after
/// `S 0 VFOA`, `i` is `0\n` and `x` is `\n0\n`.
@Suite struct RigctldSplitCacheTests {

    private let parser = RigctldCommandParser()

    private func ic7100() async throws -> (RigctldCommandHandler, MockTransport, ([UInt8]) -> Data) {
        let mock = MockTransport()
        let rig = try RigController(radio: .Icom.ic7100(), transport: mock)
        try await rig.connect()
        await mock.reset()
        let frame = { (body: [UInt8]) in Data([0xFE, 0xFE, 0x88, 0xE0] + body + [0xFD]) }
        // 14.080 MHz USB on whatever is selected.
        await mock.setResponse(for: frame([0x03]),
                               response: Data([0xFE, 0xFE, 0xE0, 0x88, 0x03, 0x00, 0x00, 0x08, 0x14, 0x00, 0xFD]))
        return (RigctldCommandHandler(rigController: rig), mock, frame)
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> String {
        await handler.handle(try RigctldRequest.parse(line, parser: parser)).formatDefault()
    }

    @Test func splitOffAnswersZeroWithoutIO() async throws {
        let (handler, mock, frame) = try await ic7100()
        #expect(try await run("S 0 VFOA", handler) == "RPRT 0\n")
        #expect(await mock.recordedWrites == [frame([0x0F, 0x00])])
        await mock.reset()
        #expect(try await run("i", handler) == "0\n")
        #expect(try await run("x", handler) == "\n0\n")
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// `s` reading split off sets the cache too.
    @Test func getSplitOffSetsTheCache() async throws {
        let (handler, mock, frame) = try await ic7100()
        await mock.setResponse(for: frame([0x0F]), response: Data([0xFE, 0xFE, 0xE0, 0x88, 0x0F, 0x00, 0xFD]))
        #expect(try await run("s", handler) == "0\nVFOA\n")
        await mock.reset()
        #expect(try await run("i", handler) == "0\n")
        #expect(await mock.recordedWrites.isEmpty)
    }

    private func dummy() async throws -> RigctldCommandHandler {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        try await rig.setFrequency(14_080_000, vfo: .b)
        return RigctldCommandHandler(rigController: rig)
    }

    /// WSJT-X with rig split: `S 1 VFOB`, `I f`, then polls `s` / `i`; leaving
    /// split, `S 0 VFOA`. Split on reads the radio as before.
    @Test func splitOnReadsTheRadio() async throws {
        let handler = try await dummy()
        #expect(try await run("S 1 VFOB", handler) == "RPRT 0\n")
        #expect(try await run("I 14081000", handler) == "RPRT 0\n")
        #expect(try await run("s", handler) == "1\nVFOB\n")
        #expect(try await run("i", handler) == "14081000\n")
        #expect(try await run("S 0 VFOA", handler) == "RPRT 0\n")
        #expect(try await run("i", handler) == "0\n")
        #expect(try await run("x", handler) == "\n0\n")
    }

    /// `I` turns split on, so `i` reads again afterwards.
    @Test func setSplitFrequencyTurnsTheCacheOn() async throws {
        let handler = try await dummy()
        #expect(try await run("S 0 VFOA", handler) == "RPRT 0\n")
        #expect(try await run("I 14082000", handler) == "RPRT 0\n")
        #expect(try await run("i", handler) == "14082000\n")
    }

    /// Before any `S` / `s` / `I` the state is unknown: `i` reads the radio,
    /// as through wave 4 (Hamlib would answer `0`; see the file note).
    @Test func unknownStateReadsTheRadio() async throws {
        let handler = try await dummy()
        #expect(try await run("i", handler) == "14080000\n")
    }
}
