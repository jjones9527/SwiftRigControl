import Foundation
import Testing
@testable import RigControl

/// `\get_modes` and `\get_mode_bandwidths` (Hamlib 11a3d065b,
/// rigctl_parse.c:3509-3633 at 814b01163). Framing was compared byte for
/// byte with `rigctld -m 1` at `SHA=814b01163`; values come from the radio.
@Suite struct RigctldGetModesTests {

    @Test func parserRecognisesBothCommands() throws {
        let parser = RigctldCommandParser()
        #expect(try parser.parse("\\get_modes") == .getModes)
        #expect(try parser.parse("\\get_mode_bandwidths USB") == .getModeBandwidths(mode: "USB"))
        #expect(throws: RigctldCommandParser.ParseError.self) { try parser.parse("\\get_mode_bandwidths") }
    }

    private func reply(_ line: String, radio: RadioDefinition = .dummy()) async throws -> String {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        let request = try RigctldRequest.parse(line, parser: RigctldCommandParser())
        return await handler.handle(request).format(request: request, vfoMode: false)
    }

    @Test func modeListUsesHamlibTableOrderWithAliases() async throws {
        let text = try await reply("\\get_modes")
        let first = try #require(text.split(separator: "\n").first)
        // CWR and RTTYR print twice, as rig_strrmodes walks mode_str (misc.c:461).
        #expect(first.hasPrefix("AM AM-D CW USB LSB RTTY FM FM-D WFM CWR CW-R RTTYR RTTY-R "))
        #expect(!text.contains("RPRT"))   // ARG_OUT: no RPRT in default mode
    }

    /// `\dump_caps` lists the modes in Hamlib's mode-bit order
    /// (`rig_sprintf_mode`, `src/sprintflst.c:99-127` at `ba5c3640c`), the
    /// same on every run; it used to follow `Set` iteration order.
    @Test(arguments: [RadioDefinition.dummy(), .Icom.ic7100(), .Icom.ic9700()])
    func dumpCapsModesAreInHamlibBitOrder(radio: RadioDefinition) async throws {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        let lines = await handler.handle(.dumpCapabilities).data
        let start = try #require(lines.firstIndex(of: "Modes:"))
        let names = lines[(start + 1)...].prefix { $0.hasPrefix("  ") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(names.count == radio.capabilities.supportedModes.count)
        let bits = names.map { RigctldCommandHandler.hamlibModeBit(named: $0) ?? Int.max }
        #expect(bits == bits.sorted())
        // Deterministic: a second handler prints the same list.
        let again = await RigctldCommandHandler(rigController: rig).handle(.dumpCapabilities).data
        #expect(again == lines)
    }

    @Test func bandwidthRecordsUseSprintfFreq() async throws {
        let text = try await reply("\\get_modes")
        #expect(text.contains("\nBandwidths:\n\tAM\tNormal: 6.0000 kHz,\tNarrow: 0.0 Hz,\tWide: 0.0 Hz\n"))
        #expect(text.contains("\n\tCW\tNormal: 500.0 Hz,\tNarrow: 0.0 Hz,\tWide: 0.0 Hz\n"))
        #expect(text.contains("\n\tWFM\tNormal: 150.0000 kHz,"))
    }

    @Test func extendedLabelsOnlyTheModeList() async throws {
        let text = try await reply("+\\get_modes")
        #expect(text.hasPrefix("get_modes:\nModes: AM "))
        #expect(text.hasSuffix("\nRPRT 0\n"))
    }

    @Test func commaSeparatorDropsCommasInsideRecords() async throws {
        let text = try await reply(",\\get_modes")
        #expect(text.hasPrefix("get_modes:,Modes: AM "))
        #expect(text.contains(",\tAM\tNormal: 6.0000 kHz\tNarrow: 0.0 Hz\tWide: 0.0 Hz,"))
        #expect(text.hasSuffix(",RPRT 0\n"))
    }

    @Test func modeBandwidths() async throws {
        #expect(try await reply("\\get_mode_bandwidths USB") == "Mode=USB\nNormal=2400Hz\nNarrow=0Hz\nWide=0Hz\nRPRT 0\n")
        // An alias prints the canonical name (rig_strrmode).
        #expect(try await reply("+\\get_mode_bandwidths CW-R")
                == "get_mode_bandwidths: CW-R\nMode=CWR\nNormal=500Hz\nNarrow=0Hz\nWide=0Hz\nRPRT 0\n")
        // Unknown names are case-sensitive and print nothing (rig_parse_mode).
        #expect(try await reply("\\get_mode_bandwidths usb") == "RPRT 0\n")
        #expect(try await reply("\\get_mode_bandwidths FOO") == "RPRT 0\n")
    }

    @Test func frequencyText() {
        #expect(RigctldCommandHandler.hamlibFrequencyText(0) == "0.0 Hz")
        #expect(RigctldCommandHandler.hamlibFrequencyText(999) == "999.0 Hz")
        #expect(RigctldCommandHandler.hamlibFrequencyText(2400) == "2.4000 kHz")
        #expect(RigctldCommandHandler.hamlibFrequencyText(230_000) == "230.0000 kHz")
        #expect(RigctldCommandHandler.hamlibFrequencyText(1_500_000) == "1.5000000 MHz")
    }
}
