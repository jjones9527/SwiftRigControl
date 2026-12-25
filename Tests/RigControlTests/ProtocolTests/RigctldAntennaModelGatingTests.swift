import Foundation
import Testing
@testable import RigControl

/// `y` on Icom and Kenwood HF models, compared with which Hamlib backends
/// register `get_ant` (rigctl `-u` "Can get Ant", reference `814b01163`;
/// `rig.c:7319-7322` and `icom.c:8878-8917` at `ba5c3640c`):
/// - no `get_ant` (IC-7300, IC-9700, TS-450S, ...): `rig_get_ant` answers
///   `-RIG_ENAVAIL` whatever the antenna number, so `y 2` is `RPRT -11`, not
///   the `RPRT -1` the bridge sent through v1.6.0;
/// - an Icom with more than two antennas other than the IC-785x: a named
///   port is `-RIG_EINVAL` (`RPRT -1`), where the bridge said `-11`.
/// Nothing is sent to the radio in either case.
@Suite struct RigctldAntennaModelGatingTests {

    private func run(_ line: String, _ radio: RadioDefinition) async throws -> (String, [Data]) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        let request = try RigctldRequest.parse(line, parser: RigctldCommandParser())
        let text = await handler.handle(request).format(request: request, vfoMode: false)
        return (text, await mock.recordedWrites)
    }

    @Test(arguments: [RadioDefinition.Icom.ic7300(), .Icom.ic9700(), .Icom.ic7100(), .Kenwood.ts450S],
          ["y 0", "y 1", "y 2", "y 5"])
    func noGetAntIsENAVAILForEveryNumber(radio: RadioDefinition, line: String) async throws {
        let (text, writes) = try await run(line, radio)
        #expect(text == "RPRT -11\n")
        #expect(writes.isEmpty)
    }

    @Test(arguments: ["y 1", "y 3"])
    func namedPortOnANonIC785xIcomIsEINVAL(line: String) async throws {
        let (text, writes) = try await run(line, .Icom.icR8600())
        #expect(text == "RPRT -1\n")
        #expect(writes.isEmpty)
    }

    /// The argument check still comes first (rigctl_parse.c:218).
    @Test func outOfRangeNumberIsStillEINVAL() async throws {
        #expect(try await run("y 33", .Icom.ic7300()).0 == "RPRT -1\n")
    }
}
