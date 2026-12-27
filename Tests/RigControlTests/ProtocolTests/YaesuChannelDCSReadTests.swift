import Foundation
import Testing
@testable import RigControl

/// DCS in Yaesu memory reads (Hamlib `ba5c3640c`).
///
/// - FTX-1: tone mode 3 reads `CN01` into `dcs_code` (`ftx1_mem.c:478-486`),
///   the three-digit field as it stands.
/// - newcat: `newcat_get_channel` reads P8 only as 1 (tone squelch) or 2
///   (tone) and drops anything else (`newcat.c:8022-8039`). `h` keeps that;
///   `getMemoryChannel` refuses the channel instead of returning "no tone".
@Suite struct YaesuChannelDCSReadTests {

    private func make(_ radio: RadioDefinition, id: String)
        async throws -> (RigController, RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("\(id);".utf8))
        return (rig, RigctldCommandHandler(rigController: rig), mock)
    }

    private func reply(_ mock: MockSerialTransport, _ command: String, _ response: String) async {
        await mock.setResponse(for: Data("\(command);".utf8), response: Data("\(response);".utf8))
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
    }

    // MARK: - FTX-1

    @Test func ftx1DCSChannelReadsCN01IntoTheDCSCode() async throws {
        // 145.5 MHz FM, memory, tone mode 3 (DCS), no shift; CN01 field 023.
        let (_, handler, mock) = try await make(.Yaesu.ftx1, id: "ID0840")
        await reply(mock, "MR00005", "MR00005145500000+000000413000")
        await reply(mock, "VM0", "VM000")
        await reply(mock, "MC0", "MC000009")
        await reply(mock, "CN01", "CN01023")
        let response = await handler.handle(.getChannel(target: "5", readOnly: 1))
        #expect(response.returnCode == .ok)
        #expect(response.data[5].hasPrefix("CTCSS: 0.0Hz, CTCSSsql: 0.0Hz, DCS: 2.3, DCSsql: 0.0"))
        #expect(await writes(mock) == ["MR00005;", "VM0;", "MC0;", "MC000005;", "CN01;", "VM000;"])
    }

    @Test func ftx1DCSReadIsBestEffort() async throws {
        let (rig, _, mock) = try await make(.Yaesu.ftx1, id: "ID0840")
        let yaesu = try #require(await rig.rawProtocol as? YaesuCATProtocol)
        await reply(mock, "MR00005", "MR00005145500000+000000413000")
        await reply(mock, "CN01", "?")
        let channel = try await yaesu.readNativeChannel(5, isMemory: true)
        #expect(channel.dcsCode == 0)
        #expect(channel.ctcssTone == 0)
    }

    // MARK: - newcat P8

    /// FT-991A `MT005`: 145.5 MHz FM, memory, P8 `3`, tone 00, shift +.
    private static let dcsRecord = "MT005145500000+0000004130010"

    @Test func newcatGetMemoryChannelRefusesAP8ItDoesNotRead() async throws {
        let (rig, _, mock) = try await make(.Yaesu.ft991A, id: "ID0670")
        await reply(mock, "MT005", Self.dcsRecord)
        await #expect {
            _ = try await rig.getMemoryChannel(5)
        } throws: { error in
            guard case RigError.unsupportedOperation(let message) = error else { return false }
            return message.contains("tone mode 3")
        }
        #expect(await writes(mock) == ["MT005;"])
    }

    @Test(arguments: ["3", "4", "9"])
    func newcatNativeReadKeepsHamlibsNoTone(p8: String) async throws {
        let (_, handler, mock) = try await make(.Yaesu.ft991A, id: "ID0670")
        await reply(mock, "MT005", Self.dcsRecord.replacingOccurrences(of: "4130", with: "41\(p8)0"))
        let response = await handler.handle(.getChannel(target: "5", readOnly: 1))
        #expect(response.returnCode == .ok)
        #expect(response.data[5].hasPrefix("CTCSS: 0.0Hz, CTCSSsql: 0.0Hz, DCS: 0.0"))
    }

    @Test(arguments: [("0", nil, nil), ("1", nil, 67.0), ("2", 67.0, nil)] as [(String, Double?, Double?)])
    func newcatReadsTheP8ValuesHamlibReads(p8: String, tone: Double?, squelch: Double?) async throws {
        let (rig, _, mock) = try await make(.Yaesu.ft991A, id: "ID0670")
        await reply(mock, "MT005", Self.dcsRecord.replacingOccurrences(of: "4130", with: "41\(p8)0"))
        let channel = try await rig.getMemoryChannel(5)
        #expect(channel.toneFrequency == tone)
        #expect(channel.toneSqelchFrequency == squelch)
        #expect(channel.frequency == 145_500_000)
    }
}
