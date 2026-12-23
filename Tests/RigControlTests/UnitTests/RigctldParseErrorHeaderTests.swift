import Foundation
import Testing
@testable import RigControl

/// The reply to a line that does not parse. Expected bytes were captured from
/// Hamlib `rigctld -m 1` at `SHA=814b01163` (rigctl_parse.c:2680-2723).
@Suite struct RigctldParseErrorHeaderTests {

    private func reply(_ line: String, extended: Bool = false, vfoMode: Bool = false) -> String {
        #expect(throws: RigctldCommandParser.ParseError.self) {
            _ = try RigctldRequest.parse(line, parser: RigctldCommandParser())
        }
        return RigctldWireFormat.parseErrorReply(for: line, sessionExtended: extended, vfoMode: vfoMode)
    }

    @Test func defaultModeIsABareRPRT() {
        #expect(reply("F abc") == "RPRT -1\n")
        #expect(reply("\\set_freq abc") == "RPRT -1\n")
    }

    @Test func plusPrefixPrintsTheHeaderFirst() {
        #expect(reply("+F abc") == "set_freq: abc\nRPRT -1\n")
        #expect(reply("+\\set_freq abc") == "set_freq: abc\nRPRT -1\n")
        #expect(reply("+T x") == "set_ptt: x\nRPRT -1\n")
        #expect(reply("+S x VFOA") == "set_split_vfo: x VFOA\nRPRT -1\n")
        #expect(reply("+I x") == "set_split_freq: x\nRPRT -1\n")
        #expect(reply("+\\set_powerstat x") == "set_powerstat: x\nRPRT -1\n")
    }

    @Test func punctuationSeparatorEndsTheHeader() {
        #expect(reply(";F abc") == "set_freq: abc;RPRT -1\n")
        #expect(reply("|F abc") == "set_freq: abc|RPRT -1\n")
        #expect(reply(",F abc") == "set_freq: abc,RPRT -1\n")
    }

    @Test func extendedSessionPrintsTheHeaderWithoutAPrefix() {
        #expect(reply("F abc", extended: true) == "set_freq: abc\nRPRT -1\n")
    }

    @Test func vfoModeHeaderNamesTheVFO() {
        // `rigctld -o`: `+F VFOA abc` answers `set_freq: VFOA:abc\nRPRT -1\n`.
        #expect(reply("+F VFOA abc", vfoMode: true) == "set_freq: VFOA:abc\nRPRT -1\n")
    }

    @Test func unknownCommandsKeepNoHeader() {
        // Hamlib is silent here; the bridge answers RPRT -1 (intentional, 2026-12-06).
        #expect(reply("+\\nosuch 1") == "RPRT -1\n")
        #expect(reply("+@") == "RPRT -1\n")
    }
}
