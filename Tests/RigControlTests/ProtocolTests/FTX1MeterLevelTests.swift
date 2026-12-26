import Foundation
import Testing
@testable import RigControl

/// FTX-1 `L METER`: Hamlib `ba5c3640c` `ftx1_set_meter_switch`
/// (`ftx1_audio.c:1437-1480`) reads `MS;`, replaces the Main digit and
/// writes `MS<main><sub>;`, with `ftx1_meter_to_cat` (`ftx1_audio.c:1402`):
/// PO 0, COMP 1, ALC 2, VDD 3, IC 4, SWR 5. Its `default: return 0` also
/// turns a value that is no meter (the refused-rows harness's `L METER 0.5`,
/// i.e. RIG_METER_NONE) into PO and writes `MS00;`; newcat rejects it
/// (`newcat.c:4441-4443`, -RIG_EINVAL), and so does this adapter, before I/O.
@Suite struct FTX1MeterLevelTests {

    private let parser = RigctldCommandParser()

    private func make() async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: .Yaesu.ftx1, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0840;".utf8))
        await mock.setResponse(for: Data("MS;".utf8), response: Data("MS13;".utf8))
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    /// RIG_METER_* bit -> the Main digit, the Sub digit (3) kept.
    @Test(arguments: [(32, "MS03;"), (2, "MS13;"), (4, "MS23;"), (64, "MS33;"), (8, "MS43;"), (1, "MS53;")])
    func everyMeterKeepsTheSubDigit(value: (Int, String)) async throws {
        let (handler, mock) = try await make()
        let response = await handler.handle(try parser.parse("L METER \(value.0)"))
        #expect(response.returnCode == .ok)
        #expect(await writes(mock) == ["MS;", value.1, "ID;"])
    }

    @Test(arguments: ["0", "0.5", "16"])
    func aValueThatIsNoMeterIsRefusedBeforeIO(value: String) async throws {
        let (handler, mock) = try await make()
        let response = await handler.handle(try parser.parse("L METER \(value)"))
        #expect(response.returnCode != .ok)
        #expect(await writes(mock).isEmpty)
    }
}
