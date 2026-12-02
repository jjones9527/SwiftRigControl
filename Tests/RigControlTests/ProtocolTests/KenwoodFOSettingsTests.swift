import Foundation
import Testing
@testable import RigControl

@Suite struct KenwoodFOSettingsTests {
    // Independent complete record fixtures from the layouts in Hamlib's
    // thd72.c, tmd710.c and thd7x.c, including unrelated non-default fields.
    private let classic = "FO 1,0435000000,1,2,1,1,1,1,08,09,002,00600000,0"
    private let modern = "FO 1,0435000000,0000600000,A,B,4,0,2,1,1,1,1,1,2,08,09,002,3,CQCQCQ  ,1,42"

    @Test(arguments: [KenwoodFOLayout.thd72, .thd74, .tm])
    func writePreservesEveryUnrelatedField(layout: KenwoodFOLayout) throws {
        let original = try layout.parse(layout == .thd74 ? modern : classic, vfo: .b)
        let updated = layout.updating(.repeaterOffset, value: 5000000, fields: original)
        let offset = layout == .thd74 ? 2 : 11
        #expect(updated[offset] == (layout == .thd74 ? "0005000000" : "05000000"))
        for index in original.indices where index != offset { #expect(updated[index] == original[index]) }
        #expect(try layout.value(.repeaterOffset, fields: updated) == 5000000)
        #expect(try layout.value(.repeaterShift, fields: original) == -1)
    }

    @Test func fineTuningChangesOnlyFineFlagAndIndex() throws {
        let layout = KenwoodFOLayout.thd74
        let original = try layout.parse(modern, vfo: .sub)
        let fine = layout.updating(.tuningStep, value: 100, fields: original)
        #expect(fine[6] == "1" && fine[7] == "1")
        #expect(try layout.value(.tuningStep, fields: fine) == 100)
        for index in original.indices where index != 6 && index != 7 { #expect(fine[index] == original[index]) }
        let coarse = layout.updating(.tuningStep, value: 100000, fields: fine)
        #expect(coarse[3] == "B" && coarse[4] == "B" && coarse[6] == "0")
        #expect(try layout.value(.tuningStep, fields: coarse) == 100000)
    }

    @Test func handheldDisableRetainsStoredToneAndCrossState() throws {
        let layout = KenwoodFOLayout.thd74
        let original = try layout.parse(modern, vfo: .b)
        let disabled = layout.updating(.ctcssTone, value: 0, fields: original)
        #expect(disabled[8] == "0" && disabled[14] == "08")
        #expect(disabled[9] == "1" && disabled[10] == "1" && disabled[11] == "1" && disabled[17] == "3")
        #expect(try layout.value(.ctcssTone, fields: disabled) == 0)
    }

    @Test(arguments: [KenwoodFOLayout.thd72, .thd74, .tm])
    func invalidInputIsRejectedBeforeQuery(layout: KenwoodFOLayout) async throws {
        let mock = MockTransport()
        let radio = make(layout, transport: mock)
        try await radio.connect()
        let before = await mock.recordedWrites.count
        for (setting, value) in [(ReceiverSetting.tuningStep, 1234), (.ctcssTone, 886), (.repeaterOffset, -1), (.repeaterShift, 2)] {
            await #expect(throws: RigError.self) { try await radio.setReceiverSetting(setting, value: value, vfo: .b) }
        }
        #expect(await mock.recordedWrites.count == before)
    }

    @Test(arguments: [KenwoodFOLayout.thd72, .thd74, .tm])
    func actualReadModifyWriteRoundTrip(layout: KenwoodFOLayout) async throws {
        let mock = MockTransport()
        let radio = make(layout, transport: mock)
        try await radio.connect()
        let record = layout == .thd74 ? modern : classic
        let parsed = try layout.parse(record, vfo: .b)
        let updated = "FO " + layout.updating(.repeaterShift, value: 1, fields: parsed).joined(separator: ",")
        await mock.setResponse(for: Data("FO 1\r".utf8), response: Data((record + "\r").utf8))
        await mock.setResponse(for: Data((updated + "\r").utf8), response: Data((updated + "\r").utf8))
        let before = await mock.recordedWrites.count
        try await radio.setReceiverSetting(.repeaterShift, value: 1, vfo: .b)
        #expect(await Array(mock.recordedWrites.dropFirst(before)) == [Data("FO 1\r".utf8), Data((updated + "\r").utf8)])
        #expect(try await radio.receiverSetting(.ctcssTone, vfo: .b) == 885)
    }

    @Test(arguments: [KenwoodFOLayout.thd72, .thd74, .tm])
    func wrongBandOrMalformedRecordCannotBeWrittenBack(layout: KenwoodFOLayout) async throws {
        let mock = MockTransport()
        let radio = make(layout, transport: mock)
        try await radio.connect()
        let record = layout == .thd74 ? modern : classic
        for invalid in [record.replacingOccurrences(of: "FO 1,", with: "FO 0,"), record + ",junk", "FO 1,invalid", "?"] {
            await mock.setResponse(for: Data("FO 1\r".utf8), response: Data((invalid + "\r").utf8))
            let before = await mock.recordedWrites.count
            await #expect(throws: RigError.self) { try await radio.setReceiverSetting(.repeaterOffset, value: 1000000, vfo: .b) }
            #expect(await mock.recordedWrites.count == before + 1)
        }
    }

    @Test func malformedModernFieldsAreRejected() throws {
        let layout = KenwoodFOLayout.thd74
        let original = try layout.parse(modern, vfo: .b)
        for (index, invalid) in [(3,"C"),(7,"4"),(14,"42"),(16,"104"),(18,"TOO LONG CALL"),(19,"3"),(20,"100"),(6,"")] {
            var fields = original
            fields[index] = invalid
            #expect(throws: RigError.self) { try layout.parse("FO " + fields.joined(separator: ","), vfo: .b) }
        }
    }

    private func make(_ layout: KenwoodFOLayout, transport: MockTransport) -> any SupportsReceiverSettings {
        if layout == .tm { return TMFamilyCAT(transport: transport, capabilities: .full) }
        return THD72Protocol(transport: transport, capabilities: .full, family: layout == .thd72 ? .thd72 : .thd74)
    }
}
