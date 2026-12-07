import Foundation
import Testing
@testable import RigControl

/// `kenwood_set_channel`, `ts570_set_channel` and `ts2000_set_channel` through rigctld's `H`. Mock-tested only.
@Suite("Kenwood set_channel")
struct KenwoodChannelWriteTests {

    private func make(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("ID019;".utf8))
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
    }

    @Test func ts2000WritesBothSidesWithTheOffByOneDCSAndTheTrailingNewline() async throws {
        let (handler, mock) = try await make(.Kenwood.ts2000)
        // FREQ MODE TXFREQ TXMODE SPLIT RPTRSHIFT RPTROFS TS FUNC TONE CTCSS DCSCODE DCSSQL SCANGRP FLAG NAME
        let body = ["14074000", "USB", "14075000", "LSB", "1", "+", "600000", "5000", "80000", "885", "0", "0", "0", "2", "1", "TEST"]
        let response = await handler.handle(.setChannel(target: "5", body: body))
        #expect(response.returnCode == .ok)
        // Tone 88.5 Hz is index 7 (written 1-based, 08); REV is set; step 5 kHz is code 2 in the SSB table.
        let receive = ["MW0005", "00014074000", "2", "1", "1", "08", "00", "000", "1", "1", "000600000", "0", "2", "2", "TEST"].joined()
        let transmit = ["MW1005", "00014075000", "1", "1", "1", "08", "00", "001", "1", "1", "000600000", "0", "2", "2", "TEST"].joined()
        #expect(await writes(mock) == [receive + ";", transmit + ";\n;"])
    }

    @Test func ts570CutsTheTransmitFrameAtTheNULItsModeCharacterLeavesBehind() async throws {
        let (handler, mock) = try await make(.Kenwood.ts570D)
        // FREQ MODE TXFREQ TXMODE SPLIT TONE, no split.
        let response = await handler.handle(.setChannel(target: "5", body: ["14074000", "USB", "0", "None", "0", "885"]))
        #expect(response.returnCode == .ok)
        // kenwood38_ctcss_list holds 88.5 Hz at position 8; `mode_to_char` gives NUL without a split.
        let receive = ["MW0 05", "00014074000", "2", "0", "1", "08", " "].joined()
        #expect(await writes(mock) == [receive + ";", "MW1 0500000000000;"])
    }

    @Test func genericRadiosWriteReceiveThenTransmit() async throws {
        let (handler, mock) = try await make(.Kenwood.ts690S)
        // FREQ MODE TXFREQ TXMODE SPLIT FUNC FLAG: skip set.
        let response = await handler.handle(.setChannel(target: "5", body: ["7074000", "LSB", "7075000", "USB", "1", "0", "1"]))
        #expect(response.returnCode == .ok)
        let receive = ["MW0 05", "00007074000", "1", "1", "0", "00", " "].joined()
        let transmit = ["MW1 05", "00007075000", "2", "1", "0", "00", " "].joined()
        #expect(await writes(mock) == [receive + ";", transmit + ";"])
    }

    @Test func ts940UsesItsBankAndModeTable() async throws {
        let (handler, mock) = try await make(.Kenwood.ts940S)
        let response = await handler.handle(.setChannel(target: "1", body: ["14200000", "AM", "0", "None"]))
        #expect(response.returnCode == .ok)
        let receive = ["MW00", "01", "00014200000", "5", "0", "0", "00", " "].joined()
        let transmit = ["MW10", "01", "00000000000", "0", "0", "0", "00", " "].joined()
        #expect(await writes(mock) == [receive + ";", transmit + ";"])
    }

    @Test func aModeTheRadioCannotStoreIsRefusedBeforeAnyIO() async throws {
        let (handler, mock) = try await make(.Kenwood.ts690S)
        let response = await handler.handle(.setChannel(target: "5", body: ["7074000", "WFM", "0", "None", "0", "0", "0"]))
        #expect(response.returnCode == .invalidParam)
        #expect(await writes(mock).isEmpty)
    }

    @Test func pihpsdrUsesTheCommonToneList() async throws {
        let (handler, mock) = try await make(.Flex.pihpsdr)
        // Same caps as the TS-2000. 71.9 Hz is index 2 of common_ctcss_list (written 03); no split, no DCS.
        let body = ["7074000", "LSB", "0", "None", "0", "None", "0", "0", "0", "719", "0", "0", "0", "0", "0", "40M"]
        #expect(await handler.handle(.setChannel(target: "1", body: body)).returnCode == .ok)
        let frame = ["MW0001", "00007074000", "1", "0", "1", "03", "00", "000", "0", "0", "000000000", "0", "0", "0", "40M"].joined()
        #expect(await writes(mock) == [frame + ";"])
    }
}
