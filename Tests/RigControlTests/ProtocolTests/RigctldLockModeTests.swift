import Foundation
import Testing
@testable import RigControl

/// `\set_lock_mode` / `\get_lock_mode`: daemon-wide state in Hamlib rigctld
/// (`rigctl_parse.c:6550-6606`). Hamlib's `rig_set_mode` (`rig.c:2981`)
/// queries it before every mode change, so a missing handler stalled each
/// netrigctl `M` command until the client's read timeout (~8 s).
@Suite struct RigctldLockModeTests {

    private func makeHandler() async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: .Icom.ic9700(), connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    @Test func parsesLongNamesWithoutVFO() throws {
        let parser = RigctldCommandParser()
        #expect(try parser.parse("\\get_lock_mode") == .getLockMode)
        #expect(try parser.parse("\\set_lock_mode 1") == .setLockMode(1))
        #expect(throws: (any Error).self) { try parser.parse("\\set_lock_mode") }
        #expect(throws: (any Error).self) { try parser.parse("\\set_lock_mode x") }
        #expect(throws: (any Error).self) { try parser.parse("\\set_lock_mode 1 2") }
        #expect(throws: (any Error).self) { try parser.parse("\\get_lock_mode 1") }
    }

    @Test func defaultsUnlockedAndRetainsValueWithoutRadioIO() async throws {
        let (handler, mock) = try await makeHandler()

        let initial = await handler.handle(.getLockMode)
        #expect(initial.formatDefault() == "0\nRPRT 0\n")

        #expect(await handler.handle(.setLockMode(1)).returnCode == .ok)
        #expect(await handler.handle(.getLockMode).formatDefault() == "1\nRPRT 0\n")

        // Lock state is daemon bookkeeping; the radio is never queried.
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func extendedResponseUsesLockedLabel() async throws {
        let (handler, _) = try await makeHandler()
        let response = await handler.handle(.getLockMode)
        #expect(response.formatExtended() == "get_lock_mode:\nLocked: 0\nRPRT 0\n")
    }
}
