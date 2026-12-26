import Foundation
import Testing
@testable import RigControl

/// `\dump_state` ranges and tuning steps for the Kenwood handhelds and
/// mobiles, which print Hamlib's caps (``HamlibRangeManifest``) rather than
/// the bridge's band plan. The 2026-12-25 bench compared the TH-D72A bridge
/// with `rigctl -m 2033 -u` (Hamlib ba5c3640c): we carried AM on TX, printed
/// 7 RX ranges for Hamlib's 2, a 1 W low-power floor for its 50 mW, and a
/// 100 kHz step where Hamlib has 8.33 kHz (thd72.c:1711-1733).
@Suite struct RigctldDumpStateKenwoodRangeTests {

    private struct Blocks {
        let rx: [String]
        let tx: [String]
        let steps: [String]
    }

    private func blocks(_ radio: RadioDefinition) async throws -> Blocks {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let lines = await RigctldCommandHandler(rigController: rig).handle(.dumpState).data
        let rangeEnds = lines.indices.filter { lines[$0] == "0 0 0 0 0 0 0" }
        try #require(rangeEnds.count == 2)
        let stepsEnd = try #require(lines[(rangeEnds[1] + 1)...].firstIndex(of: "0 0"))
        return Blocks(
            rx: Array(lines[3..<rangeEnds[0]]),
            tx: Array(lines[(rangeEnds[0] + 1)..<rangeEnds[1]]),
            steps: Array(lines[(rangeEnds[1] + 1)..<stepsEnd])
        )
    }

    private let thd72Steps = [5000, 6250, 8330, 10000, 12500, 15000, 20000, 25000, 30000, 50000]
        .map { "0x200021 \($0)" }

    @Test(arguments: [RadioDefinition.Kenwood.thd72A, RadioDefinition.Kenwood.thd72])
    func thd72MatchesHamlibModel2033(radio: RadioDefinition) async throws {
        let dump = try await blocks(radio)
        // range_list2: rig.c:1279-1282 swaps the lists into the state, so
        // rigctld prints the TX bands first and the RX bands second.
        #expect(dump.rx == [
            "144000000 148000000 0x200020 50 5000 0x3 0x0",
            "430000000 440000000 0x200020 50 5000 0x3 0x0",
        ])
        #expect(dump.tx == [
            "118000000 174000000 0x200021 -1 -1 0x3 0x0",
            "320000000 524000000 0x200021 -1 -1 0x3 0x0",
        ])
        #expect(dump.steps == thd72Steps)
    }

    @Test func thd74TransmitsFMOnlyAndSteps100kHz() async throws {
        let dump = try await blocks(.Kenwood.thd74)
        // range_list2, swapped as rigctld prints it (rig.c:1279-1282).
        #expect(dump.tx.count == 2)
        #expect(dump.tx.allSatisfy { $0.contains(" 0x12000ef -1 -1 0x3 0x0") })
        #expect(dump.rx == [
            "144000000 148000000 0x20 50 5000 0x3 0x0",
            "430000000 440000000 0x20 50 5000 0x3 0x0",
        ])
        #expect(dump.steps.first == "0x12000ef 5000")
        #expect(dump.steps.last == "0x12000ef 100000")
        #expect(!dump.steps.contains("0x12000ef 8330"))
    }

    /// TH-D75 uses range_list1 (thd74.c, model 2059), band A and band B separately.
    @Test func thd75PrintsBandAAndBandBRanges() async throws {
        let dump = try await blocks(.Kenwood.thd75)
        #expect(dump.rx == [
            "136000000 174000000 0x1200020 -1 -1 0x1 0x0",
            "410000000 470000000 0x1200020 -1 -1 0x1 0x0",
            "100000 76000000 0x12000ef -1 -1 0x2 0x0",
            "76000000 108000000 0x40 -1 -1 0x2 0x0",
            "108000000 524000000 0x12000ef -1 -1 0x2 0x0",
        ])
        #expect(dump.tx == [
            "144000000 146000000 0x1200020 50 5000 0x1 0x0",
            "430000000 440000000 0x1200020 50 5000 0x1 0x0",
        ])
        #expect(dump.steps.count == 16)
        #expect(dump.steps.first == "0x12000ef 20")
    }

    /// tmd710.c range_list1: 50 W on 2 m, 35 W on 70 cm, 5 W low; MEM in the VFO mask.
    @Test(arguments: [RadioDefinition.Kenwood.tmD710, RadioDefinition.Kenwood.tmV71])
    func tmFamilyMatchesHamlib(radio: RadioDefinition) async throws {
        let dump = try await blocks(radio)
        #expect(dump.rx == [
            "118000000 470000000 0x200021 -1 -1 0x10000001 0x0",
            "136000000 174000000 0x200020 -1 -1 0x10000003 0x0",
            "300000000 524000000 0x200020 -1 -1 0x10000003 0x0",
            "800000000 1300000000 0x200020 -1 -1 0x10000002 0x0",
        ])
        #expect(dump.tx == [
            "144000000 146000000 0x200020 5000 50000 0x10000003 0x0",
            "430000000 440000000 0x200020 5000 35000 0x10000003 0x0",
        ])
        #expect(dump.steps.map { $0.split(separator: " ")[1] }
            == ["5000", "6250", "8330", "10000", "12500", "15000", "20000", "25000", "30000", "50000", "100000"])
    }

    @Test(arguments: [RadioDefinition.Kenwood.thF6A, RadioDefinition.Kenwood.thF7E])
    func thFFamilyMatchesHamlib(radio: RadioDefinition) async throws {
        let dump = try await blocks(radio)
        let vfoA = radio.fullName == "Kenwood TH-F7E" ? "0x10000001" : "0x1"
        let vfoB = radio.fullName == "Kenwood TH-F7E" ? "0x10000002" : "0x2"
        #expect(dump.rx == [
            "144000000 146000000 0x20 -1 -1 \(vfoA) 0x1",
            "430000000 440000000 0x20 -1 -1 \(vfoA) 0x1",
            "100000 470000000 0x6f -1 -1 \(vfoB) 0x3",
            "470000000 1300000000 0x61 -1 -1 \(vfoB) 0x1",
        ])
        #expect(dump.tx == [
            "144000000 146000000 0x20 50 5000 \(vfoA) 0x1",
            "430000000 440000000 0x20 50 5000 \(vfoA) 0x1",
        ])
        #expect(dump.steps.count == 12)
    }

    /// A netrigctl client ORs the range masks into `mode_list`
    /// (netrigctl.c:694-705), so the per-range masks must still add up to
    /// the `mode_list` that `get_modes` serves.
    @Test(arguments: HamlibRangeManifest.entries.keys.sorted())
    func rangeMasksAddUpToTheModeList(name: String) throws {
        let entry = try #require(HamlibRangeManifest.entries[name])
        let ored = (entry.rx + entry.tx).reduce(UInt64(0)) { $0 | $1.modes }
        #expect(ored == HamlibModeListManifest.entries[name])
    }

    /// rig_init keeps list 1 as declared and swaps list 2 (rig.c:1269-1282).
    @Test(arguments: HamlibRangeManifest.entries.keys.sorted())
    func stateListsFollowRigInit(name: String) throws {
        let entry = try #require(HamlibRangeManifest.entries[name])
        let swapped = entry.rangeList == 2
        #expect(entry.rx == (swapped ? entry.capsTX : entry.capsRX))
        #expect(entry.tx == (swapped ? entry.capsRX : entry.capsTX))
        // The caps RX ranges carry no power; the caps TX ranges do.
        #expect(entry.capsRX.allSatisfy { $0.lowPower == -1 && $0.highPower == -1 })
        #expect(entry.capsTX.allSatisfy { $0.highPower > 0 })
    }

    /// Every manifest key must name a catalog radio, or its entry is dead data.
    @Test func everyManifestKeyIsACatalogRadio() {
        let names = Set(RadioDefinition.Kenwood.allRadios.map(\.fullName))
        for key in HamlibRangeManifest.entries.keys {
            #expect(names.contains(key), "\(key) is not a RadioDefinition.fullName")
        }
    }
}
