import Foundation
import Testing
@testable import RigControl

/// The filter list `dump_state` prints and `get_modes` / `get_mode_bandwidths`
/// read. Expected text was captured from the reference `rigctl`
/// (`SHA=814b01163`; the `.filters` of these models are unchanged at
/// `ba5c3640c`) against `simic7100`, `simic7600` and `simic9700`, and checked
/// against `ic7100.c:352-366`, `ic7600.c:296-310`, `ic9700.c:397-411`,
/// `k2.c:209-213`, `id51.c:168-171` and `thd72.c:1734-1738` at `ba5c3640c`.
/// Through v1.6.0 every radio printed `0x1ff 3000` / `0x1ff 500`, and
/// Narrow / Wide were always 0.
@Suite struct RigctldFilterListTests {

    private func reply(_ line: String, radio: RadioDefinition) async throws -> String {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        let request = try RigctldRequest.parse(line, parser: RigctldCommandParser())
        return await handler.handle(request).format(request: request, vfoMode: false)
    }

    /// The lines between the tuning-step and filter terminators.
    private func filterLines(_ radio: RadioDefinition) async throws -> [String] {
        let lines = try await reply("\\dump_state", radio: radio).components(separatedBy: "\n")
        let terminators = lines.indices.filter { lines[$0] == "0 0" }
        try #require(terminators.count == 2)
        return Array(lines[(terminators[0] + 1)..<terminators[1]])
    }

    @Test func ic7100DumpStatePrintsHamlibsFilterList() async throws {
        #expect(try await filterLines(.Icom.ic7100()) == [
            "0xc0c 2400", "0xc0c 1800", "0xc0c 3000", "0x1020 10000", "0x1020 15000", "0x1020 7000",
            "0x192 500", "0x192 250", "0x82 1200", "0x110 2400", "0x400001 6000", "0x400001 3000",
            "0x400001 9000",
        ])
    }

    @Test func k2AndHandheldDumpState() async throws {
        #expect(try await filterLines(.Elecraft.k2) == ["0xc 2500", "0x82 500", "0xc00 2500"])
        #expect(try await filterLines(.Kenwood.thd72A) == ["0x20 14000", "0x200000 7000", "0x1 9000"])
    }

    /// Bench rows 4.1 / 7.3 (2026-12-25) reported the TH-D72A bridge listing
    /// generic modes. `rigctl -m 2033 -u` (Hamlib 4.7.2, 40f63488f) prints
    /// `Mode list: AM FM FMN` and these three Bandwidths records; 2034 / 2035
    /// (TM-D710(G), TM-V71(A)) the same modes at 4 / 15 / 5 kHz. Both TH-D72
    /// definitions and both mobiles must answer that, not a capability list.
    @Test(arguments: [
        (RadioDefinition.Kenwood.thd72A, [9000, 14000, 7000]), (RadioDefinition.Kenwood.thd72, [9000, 14000, 7000]),
        (RadioDefinition.Kenwood.tmD710, [4000, 15000, 5000]), (RadioDefinition.Kenwood.tmV71, [4000, 15000, 5000]),
    ])
    func fmHandheldsAndMobilesListHamlibsModesAndWidths(radio: RadioDefinition, widths: [Int]) async throws {
        func khz(_ hz: Int) -> String { String(format: "%.4f kHz", Double(hz) / 1000) }
        let text = try await reply("\\get_modes", radio: radio)
        #expect(text == "AM FM FMN\nBandwidths:\n"
            + "\tAM\tNormal: \(khz(widths[0])),\tNarrow: 0.0 Hz,\tWide: 0.0 Hz\n"
            + "\tFM\tNormal: \(khz(widths[1])),\tNarrow: 0.0 Hz,\tWide: 0.0 Hz\n"
            + "\tFMN\tNormal: \(khz(widths[2])),\tNarrow: 0.0 Hz,\tWide: 0.0 Hz\n")
    }

    @Test func ic7100ModeRecordsMatchRigctld() async throws {
        let text = try await reply("\\get_modes", radio: .Icom.ic7100())
        for record in [
            "\tAM\tNormal: 6.0000 kHz,\tNarrow: 3.0000 kHz,\tWide: 9.0000 kHz",
            "\tCW\tNormal: 500.0 Hz,\tNarrow: 250.0 Hz,\tWide: 1.2000 kHz",
            "\tUSB\tNormal: 2.4000 kHz,\tNarrow: 1.8000 kHz,\tWide: 3.0000 kHz",
            "\tRTTY\tNormal: 500.0 Hz,\tNarrow: 250.0 Hz,\tWide: 2.4000 kHz",
            "\tFM\tNormal: 10.0000 kHz,\tNarrow: 7.0000 kHz,\tWide: 15.0000 kHz",
            "\tCWR\tNormal: 500.0 Hz,\tNarrow: 250.0 Hz,\tWide: 1.2000 kHz",
            "\tPKTUSB\tNormal: 2.4000 kHz,\tNarrow: 1.8000 kHz,\tWide: 3.0000 kHz",
            "\tFM-D\tNormal: 10.0000 kHz,\tNarrow: 7.0000 kHz,\tWide: 15.0000 kHz",
        ] {
            #expect(text.contains("\n" + record + "\n"), "missing \(record)")
        }
        // No filter for D-STAR: no record, as rigctld.
        #expect(!text.contains("\tD-STAR\tNormal"))
    }

    @Test func ic7100ModeBandwidths() async throws {
        #expect(try await reply("\\get_mode_bandwidths CWR", radio: .Icom.ic7100())
                == "Mode=CWR\nNormal=500Hz\nNarrow=250Hz\nWide=1200Hz\nRPRT 0\n")
        #expect(try await reply("\\get_mode_bandwidths PKTUSB", radio: .Icom.ic7100())
                == "Mode=PKTUSB\nNormal=2400Hz\nNarrow=1800Hz\nWide=3000Hz\nRPRT 0\n")
    }

    /// Hamlib's wide is the first later filter wider than the first one;
    /// the IC-9700 lists FM 15 kHz first, so Wide is 0 (rig.c:4064-4080).
    @Test func ic9700FMWideIsZeroAsInRigctld() async throws {
        let text = try await reply("\\get_modes", radio: .Icom.ic9700())
        #expect(text.contains("\n\tFM\tNormal: 15.0000 kHz,\tNarrow: 7.0000 kHz,\tWide: 0.0 Hz\n"))
    }

    @Test func k2ReverseCWUsesItsOwnFilter() async throws {
        // CWR is in the K2's 500 Hz entry, so rigctl_mode_bandwidths keeps it
        // and finds no narrower or wider CWR filter (rigctl_parse.c:3527-3552).
        #expect(try await reply("\\get_mode_bandwidths CWR", radio: .Elecraft.k2)
                == "Mode=CWR\nNormal=500Hz\nNarrow=0Hz\nWide=0Hz\nRPRT 0\n")
        #expect(try await reply("\\get_mode_bandwidths USB", radio: .Elecraft.k2)
                == "Mode=USB\nNormal=2500Hz\nNarrow=0Hz\nWide=0Hz\nRPRT 0\n")
    }

    @Test func id51FMHasNarrow() async throws {
        #expect(try await reply("\\get_mode_bandwidths FM", radio: .Icom.id51())
                == "Mode=FM\nNormal=12000Hz\nNarrow=6000Hz\nWide=0Hz\nRPRT 0\n")
    }

    /// Radios outside Hamlib's catalog (here the dummy) list one filter per
    /// mode at the nominal width `m` reports, so `dump_state` and
    /// `get_modes` agree.
    @Test func fallbackListsOneFilterPerMode() async throws {
        let lines = try await filterLines(.dummy())
        #expect(lines.contains("0x4 2400"))       // USB
        #expect(lines.contains("0x2 500"))        // CW
        #expect(!lines.contains("0x1ff 3000"))
        #expect(lines.allSatisfy { line in
            guard let mask = UInt64(line.split(separator: " ")[0].dropFirst(2), radix: 16) else { return false }
            return mask.nonzeroBitCount == 1
        })
    }

    @Test func passbandHelpersFollowHamlib() {
        typealias F = HamlibFilterManifest.Filter
        let filters = [F(modes: 0xc, width: 2400), F(modes: 0xc, width: 1800), F(modes: 0xc, width: 3000)]
        #expect(RigctldCommandHandler.passbandNormal(0x4, in: filters) == 2400)
        #expect(RigctldCommandHandler.passband(0x4, wider: false, in: filters) == 1800)
        #expect(RigctldCommandHandler.passband(0x4, wider: true, in: filters) == 3000)
        #expect(RigctldCommandHandler.passbandNormal(0x1, in: filters) == 0)
    }

    /// Every catalog radio but these has Hamlib's own filter list; these
    /// fall back to one nominal filter per mode.
    @Test func fallbackRadiosAreTheOnesHamlibsCatalogLacks() {
        let fallback = RadioDefinition.allSupportedRadios.map(\.fullName)
            .filter { HamlibFilterManifest.entries[$0] == nil }
        #expect(Set(fallback) == Self.fallbackRadios)
    }

    /// Hamlib's (tr)uSDX declares no `.filters` ("Filters: None" in
    /// `rigctl -m 2055 -u` at ba5c3640c), so the generator skips it.
    static let fallbackRadios: Set<String> = ["DL2MAN truSDX"]
}
