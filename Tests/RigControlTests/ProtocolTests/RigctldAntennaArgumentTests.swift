import Foundation
import Testing
@testable import RigControl

/// `set_ant` / `get_ant` antenna-number validation as Hamlib c615128f2 does
/// it: before the rig is asked, `parse_antenna_number` (`rigctl_parse.c:218`)
/// accepts only 1...32 for `set_ant` (`:5665`) and 0...32 for `get_ant`
/// (`:5687`) and answers `RPRT -1` otherwise, so a radio without antenna
/// support still reports the bad argument, not `-11`. Bytes captured from
/// `rigctld -m 1` at c615128f2.
@Suite struct RigctldAntennaArgumentTests {

    private func reply(_ line: String) async throws -> String {
        let rig = try RigController(radio: .dummy(), connection: .mock)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        let request = try RigctldRequest.parse(line, parser: RigctldCommandParser())
        return await handler.handle(request.command).format(request: request, vfoMode: false)
    }

    @Test(arguments: ["Y 0 0", "Y 33 0", "Y -1 0", "Y 4294967297 0", "y 33", "y -1", "y 4294967296"])
    func outOfRangeAntennaIsInvalidParam(_ line: String) async throws {
        #expect(try await reply(line) == "RPRT -1\n")
    }

    @Test func extendedReplyKeepsHeader() async throws {
        #expect(try await reply("+Y 0 0") == "set_ant: 0 0\nRPRT -1\n")
        #expect(try await reply("+Y 33 0") == "set_ant: 33 0\nRPRT -1\n")
        #expect(try await reply("+y 33") == "get_ant: 33\nRPRT -1\n")
    }

    /// In-range numbers still reach the radio; the dummy has no antenna
    /// switching, so it answers `-11` as Hamlib's `rig_set_ant` would.
    @Test func inRangeAntennaReachesRadio() async throws {
        #expect(try await reply("Y 1 0") == "RPRT -11\n")
        #expect(try await reply("Y 32 0") == "RPRT -11\n")
    }
}
