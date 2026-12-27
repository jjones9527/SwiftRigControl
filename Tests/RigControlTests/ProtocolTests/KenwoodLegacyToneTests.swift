import Foundation
import Testing
@testable import RigControl

/// TS-570D/S and TS-850S memory tones. `ts570_set_channel` / `ts850_set_channel`
/// number tones from 1 in `kenwood38_ctcss_list` (ts570.c:708-723, ts850.c:529-544
/// at ba5c3640c), as the backends' `tone_table_base = 1` says the radios do;
/// `kenwood_get_channel` reads the field from 0 (kenwood.c:6619-6631). The memory
/// API writes and reads from 1; the rigctld `h` read keeps Hamlib's 0-based
/// reading. Mock-tested only.
@Suite struct KenwoodLegacyToneTests {

    private func make(_ radio: RadioDefinition, id: String) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        await mock.setResponse(for: Data("ID;".utf8), response: Data("\(id);".utf8))
        return (rig, mock)
    }

    private func reply(_ mock: MockSerialTransport, _ command: String, _ response: String) async {
        await mock.setResponse(for: Data((command + ";").utf8), response: Data((response + ";").utf8))
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }.filter { $0 != "ID;" }
    }

    private static let repeater = MemoryChannel(number: 5, frequency: 29_620_000, mode: .fm, splitEnabled: true,
                                                txFrequency: 29_520_000, toneFrequency: 88.5)

    @Test(arguments: [(RadioDefinition.Kenwood.ts570D, "ID017"), (.Kenwood.ts570S, "ID018"), (.Kenwood.ts850S, "ID009")])
    func toneIsWrittenFromOneAndReadBack(radio: RadioDefinition, id: String) async throws {
        let (rig, mock) = try await make(radio, id: id)
        try await rig.setMemoryChannel(Self.repeater)
        // 88.5 Hz is the 8th entry of kenwood38_ctcss_list: `1` tone on, `08`.
        let receive = ["MW0 05", "00029620000", "4", "0", "1", "08", " "].joined()
        let transmit = ["MW1 05", "00029520000", "4", "0", "1", "08", " "].joined()
        #expect(await writes(mock) == [receive + ";", transmit + ";"])

        await reply(mock, "MR0 05", receive.replacingOccurrences(of: "MW", with: "MR"))
        await reply(mock, "MR1 05", transmit.replacingOccurrences(of: "MW", with: "MR"))
        #expect(try await rig.getMemoryChannel(5) == Self.repeater)
    }

    @Test func firstAndLastTonesUseNumbers01And38() async throws {
        let (rig, mock) = try await make(.Kenwood.ts570S, id: "ID018")
        for (tone, number) in [(67.0, "01"), (250.3, "38")] {
            await mock.reset()
            await mock.setResponse(for: Data("ID;".utf8), response: Data("ID018;".utf8))
            try await rig.setMemoryChannel(MemoryChannel(number: 7, frequency: 29_620_000, mode: .fm, splitEnabled: true,
                                                         txFrequency: 29_520_000, toneFrequency: tone))
            #expect(await writes(mock).first == "MW0 0700029620000401\(number) ;")
        }
    }

    @Test func aToneOutsideTheListIsRefusedBeforeIO() async throws {
        let (rig, mock) = try await make(.Kenwood.ts850S, id: "ID009")
        // 69.3 Hz is in the 42-tone list, not the 38-tone list these radios use.
        let channel = MemoryChannel(number: 5, frequency: 29_620_000, mode: .fm, splitEnabled: true,
                                    txFrequency: 29_520_000, toneFrequency: 69.3)
        await #expect(throws: RigError.self) { try await rig.setMemoryChannel(channel) }
        #expect(await writes(mock).isEmpty)
    }

    @Test func bridgeReadKeepsKenwoodGetChannelsZeroBasedIndex() async throws {
        let (rig, mock) = try await make(.Kenwood.ts570D, id: "ID017")
        await reply(mock, "MR0 05", "MR0 0500029620000401" + "08 ")
        await reply(mock, "MR1 05", "MR1 0500029520000401" + "08 ")
        let kenwood = try #require(await rig.rawProtocol as? KenwoodProtocol)
        // kenwood_get_channel: ctcss_list[8] = 91.5 Hz.
        #expect(try await kenwood.readNativeChannel(5, isMemory: true).ctcssTone == 915)
        #expect(try await rig.getMemoryChannel(5).toneFrequency == 88.5)
    }
}
