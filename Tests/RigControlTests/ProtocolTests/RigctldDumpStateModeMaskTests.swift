import Foundation
import Testing
@testable import RigControl

/// The RIG_MODE mask on `dump_state` range lines. A master netrigctl client
/// builds `mode_list` as the OR of those masks (netrigctl.c:694-705 at
/// ba5c3640c), so it must be the backend's `mode_list` (rig.c:1329-1357):
/// the OR of the range-list modes in ic7100.c:35-38 (0x1401dbf), k2.c:34
/// (0xc8e) and thd72.c:37 (0x200021). Through v1.6.0 every radio printed
/// `0x1ff` (LSB..WFM), so a K2 client listed AM, FM and WFM.
@Suite struct RigctldDumpStateModeMaskTests {

    private func reply(_ line: String, radio: RadioDefinition) async throws -> String {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        let request = try RigctldRequest.parse(line, parser: RigctldCommandParser())
        return await handler.handle(request).format(request: request, vfoMode: false)
    }

    /// RX range lines, then TX range lines (each block without its terminator).
    private func rangeLines(_ radio: RadioDefinition) async throws -> (rx: [String], tx: [String]) {
        let lines = try await reply("\\dump_state", radio: radio).components(separatedBy: "\n")
        let terminators = lines.indices.filter { lines[$0] == "0 0 0 0 0 0 0" }
        try #require(terminators.count == 2)
        return (Array(lines[3..<terminators[0]]), Array(lines[(terminators[0] + 1)..<terminators[1]]))
    }

    /// The netrigctl `mode_list`: OR of every range line's mask.
    private func clientModeList(_ ranges: (rx: [String], tx: [String])) -> UInt64 {
        (ranges.rx + ranges.tx).reduce(0) { mask, line in
            let field = line.split(separator: " ")[2]
            return mask | (UInt64(field.dropFirst(2), radix: 16) ?? 0)
        }
    }

    @Test func ic7100RangeLines() async throws {
        let ranges = try await rangeLines(.Icom.ic7100())
        #expect(ranges.rx.first == "30000 1799999 0x1401dbf -1 -1 0x3 0x3")
        #expect(ranges.rx.last == "450000001 470000000 0x1401dbf -1 -1 0x3 0x3")
        #expect(ranges.tx.first == "1800000 2000000 0x1401dbf 1000 100000 0x3 0x3")
        #expect(ranges.tx.last == "430000000 450000000 0x1401dbf 1000 100000 0x3 0x3")
        #expect(clientModeList(ranges) == 0x1401dbf)
    }

    @Test func k2RangeLines() async throws {
        let ranges = try await rangeLines(.Elecraft.k2)
        #expect(ranges.rx.first == "500000 1799999 0xc8e -1 -1 0x3 0x3")
        #expect(ranges.tx.first == "1800000 2000000 0xc8e 1000 15000 0x3 0x3")
        #expect(clientModeList(ranges) == 0xc8e)
    }

    @Test func thd72ARangeLines() async throws {
        let ranges = try await rangeLines(.Kenwood.thd72A)
        // Hamlib's own ranges (HamlibRangeManifest, thd72.c:1711-1720):
        // TX is FM / FMN only, AM is RX-only. range_list2, so rigctld prints
        // the lists swapped (rig.c:1279-1282) and so do we.
        #expect(ranges.tx.first == "118000000 174000000 0x200021 -1 -1 0x3 0x0")
        #expect(ranges.rx == [
            "144000000 148000000 0x200020 50 5000 0x3 0x0",
            "430000000 440000000 0x200020 50 5000 0x3 0x0",
        ])
        #expect(clientModeList(ranges) == 0x200021)
    }

    @Test func otherVerifiedRadiosPrintHamlibsModeList() async throws {
        // ic7600.c:35, ic9700.c:52 (less RIG_MODE_DD, bit 32, which has no
        // mode_str name and so never reaches the catalog), id51.c:38-39.
        #expect(clientModeList(try await rangeLines(.Icom.ic7600())) == 0xc040_1dbf)
        #expect(clientModeList(try await rangeLines(.Icom.ic9700())) == 0x100_01bf)
        #expect(clientModeList(try await rangeLines(.Icom.id51())) == 0x100_0021)
    }

    @Test func tuningStepsCarryTheSameMask() async throws {
        let lines = try await reply("\\dump_state", radio: .Elecraft.k2).components(separatedBy: "\n")
        let txEnd = try #require(lines.lastIndex(of: "0 0 0 0 0 0 0"))
        #expect(lines[txEnd + 1].hasPrefix("0xc8e "))
    }

    @Test func getModesListsTheSameMask() async throws {
        let k2 = try await reply("\\get_modes", radio: .Elecraft.k2)
        #expect(k2.hasPrefix("CW USB LSB CWR CW-R PKTLSB PKTUSB LSB-D USB-D\n"))
        let thd72 = try await reply("\\get_modes", radio: .Kenwood.thd72A)
        #expect(thd72.hasPrefix("AM FM FMN\n"))
        // Hamlib's IC-7100 lists no WFM or FMN (ic7100.c:35-38).
        let ic7100 = try await reply("\\get_modes", radio: .Icom.ic7100())
        #expect(ic7100.hasPrefix("AM AM-D CW USB LSB RTTY FM FM-D CWR CW-R RTTYR RTTY-R PKTLSB PKTUSB "
                                 + "LSB-D USB-D PKTFM PKTAM D-STAR\n"))
    }

    /// HAMLIB_CATALOG_2026-12-27.json covers every catalog radio, so none
    /// falls back to the capability-derived mask.
    @Test func everyManifestKeyIsARadioAndEveryRadioHasAnEntry() {
        let names = Set(RadioDefinition.allSupportedRadios.map(\.fullName))
        #expect(Set(HamlibModeListManifest.entries.keys) == names)
    }

    /// Hamlib's `mode_list` (the OR of its range modes) for the entries the
    /// ba5c3640c catalog changed: the QMX gained SSB and AM when its driver
    /// moved to qmx.c (QMX_ALL_MODES, qmx.c:33, Hamlib c5c50731d), and the
    /// QCX/QDX and (tr)uSDX entered the catalog.
    @Test func modeListsFollowHamlibBa5c3640c() {
        #expect(HamlibModeListManifest.entries["QRP Labs QMX"] == 0xc8f)
        #expect(HamlibModeListManifest.entries["QRP Labs QCX/QDX"] == 0x1bf)
        #expect(HamlibModeListManifest.entries["DL2MAN truSDX"] == 0x2f)
    }

    @Test func radioOutsideTheCatalogUsesItsSupportedModes() async throws {
        let caps = RigCapabilities(supportedModes: [.usb, .cw], frequencyRange: FrequencyRange(min: 1, max: 2))
        let ranges = try await rangeLines(.dummy(name: "Test", capabilities: caps))
        #expect(ranges.rx == ["1 2 0x6 -1 -1 0x3 0x3"])
    }
}
