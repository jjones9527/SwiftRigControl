import Foundation
import Testing
@testable import RigControl

/// `newcat_set_channel` (newcat.c:7757) through rigctld's `H`. Mock-tested only.
@Suite("Newcat set_channel")
struct NewcatChannelWriteTests {

    private func make(_ radio: RadioDefinition, ifReply: String) async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID0670;".utf8))
        await mock.setResponse(for: Data("IF;".utf8), response: Data(ifReply.utf8))
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
    }

    // FT-991A body order: FREQ, MODE, RPTRSHIFT, RIT, XIT, TONE, CTCSS.
    @Test func nineDigitRadioWritesMWThenToggles() async throws {
        let (handler, mock) = try await make(.Yaesu.ft991A, ifReply: "IF" + String(repeating: "0", count: 25) + ";")
        let body = ["145500000", "FM", "-", "120", "0", "885", "0"]
        let response = await handler.handle(.setChannel(target: "5", body: body))
        #expect(response.returnCode == .ok)
        // RIT +120 (flags 1,0), FM = 4, VFO 0, encode tone (2) index 08 (88.5 Hz), shift - = 2.
        #expect(await writes(mock) == ["IF;", "MW005145500000+012010402082;", "VM;"])
    }

    @Test func eightDigitRadioWritesEightDigitFrequencyAndXitSquelchTone() async throws {
        // A 26-character IF reply (27 with Hamlib's terminator) is the 8-digit family.
        let (handler, mock) = try await make(.Yaesu.ft891, ifReply: "IF" + String(repeating: "0", count: 24) + ";")
        let body = ["14074000", "USB", "None", "0", "-50", "0", "670"]
        let response = await handler.handle(.setChannel(target: "7", body: body))
        #expect(response.returnCode == .ok)
        // XIT -50 (flags 0,1), USB = 2, squelch tone (1) index 00, no shift.
        #expect(await writes(mock) == ["IF;", "MW00714074000-005001201000;", "VM;"])
    }

    @Test func aRejectedMWIsAnErrorAndStopsBeforeTheToggle() async throws {
        let (handler, mock) = try await make(.Yaesu.ft991A, ifReply: "IF" + String(repeating: "0", count: 25) + ";")
        // The mock answers per write, so the radio's `?;` for MW rides in front of the ID reply.
        await mock.setResponse(for: Data("ID;".utf8), response: Data("?;ID0670;".utf8))
        let body = ["145500000", "FM", "None", "0", "0", "0", "0"]
        let response = await handler.handle(.setChannel(target: "5", body: body))
        #expect(response.returnCode != .ok)
        #expect(await writes(mock).contains("VM;") == false)
    }

    @Test func channelsOutsideTheWritableRowsAreNotAvailable() async throws {
        let (handler, mock) = try await make(.Yaesu.ft991A, ifReply: "IF;")
        // 118...127 is MEM on the FT-991A but 128 is outside every row.
        let body = ["14074000", "USB", "None", "0", "0", "0", "0"]
        #expect(await handler.handle(.setChannel(target: "128", body: body)).returnCode == .invalidConfig)
        #expect(await writes(mock).isEmpty)
    }

    @Test func unwritableRowTypesAreNotAvailable() async throws {
        // FTDX-10 channels 501...510 are BAND rows: not MEM or EDGE.
        let (handler, mock) = try await make(.Yaesu.ftdx10, ifReply: "IF;")
        let body = ["14074000", "USB", "None", "0", "0", "0", "0"]
        #expect(await handler.handle(.setChannel(target: "505", body: body)).returnCode == .notSupported)
        #expect(await writes(mock).isEmpty)
    }
}
