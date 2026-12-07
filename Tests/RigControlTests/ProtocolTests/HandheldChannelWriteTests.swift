import Foundation
import Testing
@testable import RigControl

/// `th_set_channel`, `tmd710_set_channel` and the TH-D7x stubs through rigctld's `H`. Mock-tested only.
@Suite("Handheld set_channel")
struct HandheldChannelWriteTests {

    private func make(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    /// Hex function mask for the named functions, as `H` prints it.
    private func mask(_ names: [String]) -> String {
        let bits = HamlibChannelNames.functions.filter { names.contains($0.name) }.reduce(UInt64(0)) { $0 | (1 << UInt64($1.bit)) }
        return String(bits, radix: 16)
    }

    // MEM row caps: FREQ MODE WIDTH TXFREQ SPLIT RPTRSHIFT RPTROFS TS FUNC TONE CTCSS DCSCODE DCSSQL FLAG NAME.
    private func body(functions: [String]) -> [String] {
        ["145500000", "FM", "0", "145700000", "0", "-", "600000", "12500", mask(functions), "885", "0", "0", "0", "1", "Test"]
    }

    @Test func thF6AWritesTheMemoryRecordTheSplitAndTheName() async throws {
        let (handler, mock) = try await make(.Kenwood.thF6A)
        let record = "MW 0,005,00145500000,5,2,1,1,0,0,09,08,000,000600000,0"
        let padded = record + "        ,1"  // `%10s` right-aligns the lockout
        let transmit = "MW 1,005,00145700000,5"
        let name = "MNA 005,Test"
        for command in [padded, transmit, name] {
            await mock.setResponse(for: Data((command + "\r").utf8), response: Data((command + "\r").utf8))
        }
        let response = await handler.handle(.setChannel(target: "5", body: body(functions: ["REV"])))
        #expect(response.returnCode == .ok)
        #expect(await writes(mock) == [padded + "\r", transmit + "\r", name + "\r"])
    }

    @Test func thF6ARefusesAToneOutsideItsListAndAModeItCannotStore() async throws {
        let (handler, mock) = try await make(.Kenwood.thF6A)
        var tone = body(functions: [])
        tone[9] = "1234"
        #expect(await handler.handle(.setChannel(target: "5", body: tone)).returnCode == .invalidParam)
        var mode = body(functions: [])
        mode[1] = "USB-D"
        #expect(await handler.handle(.setChannel(target: "5", body: mode)).returnCode == .invalidParam)
        #expect(await writes(mock).isEmpty)
    }

    @Test func tmD710WritesTheRecordThenTheName() async throws {
        let (handler, mock) = try await make(.Kenwood.tmD710)
        let record = "ME 005,0145500000,4,2,1,1,0,0,08,00,000,00600000,0,0145700000,0,1"
        let name = "MN 005,Test"
        for command in [record, name] {
            await mock.setResponse(for: Data((command + "\r").utf8), response: Data((command + "\r").utf8))
        }
        let response = await handler.handle(.setChannel(target: "5", body: body(functions: ["REV", "TONE"])))
        #expect(response.returnCode == .ok)
        #expect(await writes(mock) == [record + "\r", name + "\r"])
    }

    @Test func tmD710RefusesAStepThatIsNotInItsTable() async throws {
        let (handler, mock) = try await make(.Kenwood.tmD710)
        var values = body(functions: [])
        values[7] = "7500"
        #expect(await handler.handle(.setChannel(target: "5", body: values)).returnCode == .invalidParam)
        #expect(await writes(mock).isEmpty)
    }

    @Test func thD72AlwaysAnswersInvalidAndThD74NotImplemented() async throws {
        let rig72 = try RigController(radio: .Kenwood.thd72, connection: .mock)
        try await rig72.connect()
        let native72 = try #require(await rig72.rawProtocol as? any SupportsNativeChannelWrite)
        await #expect(throws: RigError.self) { try await native72.writeNativeChannel(NativeChannel(number: 1, frequency: 145_500_000, mode: "FM")) }
        let rig74 = try RigController(radio: .Kenwood.thd74, connection: .mock)
        try await rig74.connect()
        let native74 = try #require(await rig74.rawProtocol as? any SupportsNativeChannelWrite)
        await #expect(throws: NativeChannelError.notImplemented) { try await native74.writeNativeChannel(NativeChannel(number: 1)) }
    }

    // MARK: TH-D74 / TH-D75 (thd74_get_channel, thd74_set_channel)

    private func respond(_ mock: MockSerialTransport, _ command: String, _ reply: String) async {
        await mock.setResponse(for: Data((command + "\r").utf8), response: Data((reply + "\r").utf8))
    }

    @Test func thD75ReadsAMemoryRecord() async throws {
        let (handler, mock) = try await make(.Kenwood.thd75)
        await respond(mock, "ME 005", "ME 005,0145500000,0000600000,5,5,0,0,0,1,0,0,0,0,0,2,08,08,000,0,CQCQCQ,0,00,0")
        let response = await handler.handle(.getChannel(target: "5", readOnly: 0))
        #expect(response.returnCode == .ok)
        #expect(response.data[2].contains("Mode:   FM"))
        #expect(response.data[4].contains("Shift: -"))
        #expect(response.data[5].hasPrefix("CTCSS: 88.5Hz, CTCSSsql: 0.0Hz"))
        await respond(mock, "ME 006", "N")
        #expect(await handler.handle(.getChannel(target: "6", readOnly: 1)).returnCode == .notSupported)
    }

    @Test func thD75WritesANewRecordWithHamlibsDefaults() async throws {
        let (handler, mock) = try await make(.Kenwood.thd75)
        await respond(mock, "ME 005", "N")
        let record = "ME 005,0145500000,0000600000,0,0,0,0,0,1,0,0,0,0,0,2,08,08,000,0,CQCQCQ,0,00,0"
        await respond(mock, record, record)
        // FREQ MODE WIDTH TXFREQ SPLIT RPTRSHIFT RPTROFS TS FUNC TONE CTCSS DCSCODE DCSSQL FLAG
        let body = ["145500000", "FM", "0", "0", "0", "-", "600000", "5000", "0", "885", "0", "0", "0", "0"]
        #expect(await handler.handle(.setChannel(target: "5", body: body)).returnCode == .ok)
        #expect(await writes(mock) == ["ME 005\r", record + "\r"])
    }

    @Test func thD75ErasesWhenTheFrequencyIsZeroAndRefusesANameOrData() async throws {
        let (handler, mock) = try await make(.Kenwood.thd75)
        await respond(mock, "ME 005,", "ME 005")
        await respond(mock, "ME 005", "N")
        let erase = ["0", "", "0", "0", "0", "None", "0", "0", "0", "0", "0", "0", "0", "0"]
        #expect(await handler.handle(.setChannel(target: "5", body: erase)).returnCode == .ok)
        #expect(await writes(mock) == ["ME 005,\r", "ME 005\r"])
        await mock.reset()
        var data = ["145500000", "FM", "0", "0", "0", "None", "0", "5000", "0", "0", "0", "0", "0", "2"]
        data[13] = "2"  // RIG_CHFLAG_DATA
        #expect(await handler.handle(.setChannel(target: "5", body: data)).returnCode == .invalidParam)
        #expect(await writes(mock).isEmpty)
    }

    @Test func thD74WritesAreNotImplemented() async throws {
        let (handler, mock) = try await make(.Kenwood.thd74)
        // TH-D74 caps have no DCS or FLAG fields: FREQ MODE WIDTH TXFREQ SPLIT RPTRSHIFT RPTROFS TS FUNC TONE CTCSS (+ NAME).
        let short = ["145500000", "FM", "0", "0", "0", "None", "0", "5000", "0", "0", "0", "name"]
        #expect(await handler.handle(.setChannel(target: "5", body: short)).returnCode == .notImplemented)
        #expect(await writes(mock).isEmpty)
    }

    @Test func thD72ReadsAtHamlibsFixedOffsets() async throws {
        let (handler, mock) = try await make(.Kenwood.thd72)
        let data = ["0145500000", "4", "2", "0", "1", "0", "0", "0", "08", "00", "000", "0", "00600000", "1"].joined(separator: ",")
        await respond(mock, "ME 005", "ME 005," + data)
        await respond(mock, "MN 005", "MN 005,NAME")
        let response = await handler.handle(.getChannel(target: "5", readOnly: 1))
        #expect(response.returnCode == .ok)
        #expect(response.data[0] == "Channel: 5, Name: 'NAME'")
        #expect(response.data[2] == "Freq:   145.5000000 MHz\tMode:   FMN\tWidth:   5.0000 kHz")
        #expect(response.data[4].hasPrefix("Shift: -, Offset: +600.0000 kHz, Step: 12.5000 kHz"))
        #expect(response.data[5].hasPrefix("CTCSS: 88.5Hz"))
        #expect(await handler.handle(.getChannel(target: "5", readOnly: 0)).returnCode == .notImplemented)
    }
}
