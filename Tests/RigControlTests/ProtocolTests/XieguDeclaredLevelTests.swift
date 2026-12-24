import Foundation
import Testing
@testable import RigControl

/// The bridge answers `L` / `l` on the Xiegu CI-V radios as rigctld does:
/// a level the Hamlib backend does not declare is `RPRT -11` before anything
/// is sent (`src/settings.c:91-94`, `175-178` at ba5c3640c), and it is left
/// out of `dump_state`'s masks. G90: `G90_LEVELS` (`rigs/icom/xiegu.c:141`);
/// X6100 and X6200: `X108G_LEVELS` (`xiegu.c:54`). Mock-tested only.
@Suite struct XieguDeclaredLevelTests {

    private func session(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (RigctldCommandHandler(rigController: rig), mock)
    }

    private static func bit(_ n: Int) -> UInt64 { UInt64(1) << UInt64(n) }

    /// Through v1.6.0 `L MICGAIN 0.5` on a G90 sent `14 0B 01 28`.
    @Test func g90RefusesUndeclaredLevelsBeforeWriting() async throws {
        let (handler, mock) = try await session(.Xiegu.g90)
        for name in ["MICGAIN", "MONITOR_GAIN", "VOXGAIN", "NB", "NR", "COMP", "IF", "PBT_IN", "NOTCHF_RAW", "VOXDELAY"] {
            let set = await handler.handle(.setLevel(name: name, value: "0.5"))
            #expect(set.formatDefault() == "RPRT -11\n", "L \(name)")
            #expect(await handler.handle(.getLevel(name: name)).returnCode == .notSupported, "l \(name)")
        }
        for name in ["ALC", "COMP_METER", "RFPOWER_METER"] {
            #expect(await handler.handle(.getLevel(name: name)).returnCode == .notSupported, "l \(name)")
        }
        // Read-only meters are never settable (RIG_LEVEL_SET, rig.h:1208).
        #expect(await handler.handle(.setLevel(name: "SWR", value: "1")).returnCode != .ok)
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// A declared level still reaches the radio: `L AF 0.5` is `14 01 01 28`.
    @Test func g90DeclaredLevelStillWrites() async throws {
        let (handler, mock) = try await session(.Xiegu.g90)
        let sent = Data([0xFE, 0xFE, 0x88, 0xE0, 0x14, 0x01, 0x01, 0x28, 0xFD])
        await mock.setResponse(for: sent, response: Data([0xFE, 0xFE, 0xE0, 0x88, 0xFB, 0xFD]))
        #expect(await handler.handle(.setLevel(name: "AF", value: "0.5")).returnCode == .ok)
        #expect(await mock.recordedWrites == [sent])
    }

    @Test func g90MasksLeaveOutUndeclaredLevels() async throws {
        let (handler, _) = try await session(.Xiegu.g90)
        let masks = await handler.hamlibLevelMasks()
        let declared = try #require(RigctldCommandHandler.hamlibDeclaredLevelMasks["Xiegu G90"])
        #expect(masks.get & ~declared.get == 0)
        #expect(masks.set & ~declared.set == 0)
        for n in [8, 13, 16, 21, 37, 38] {               // NR MICGAIN COMP VOXGAIN MONITOR_GAIN NB
            #expect(masks.get & Self.bit(n) == 0 && masks.set & Self.bit(n) == 0, "bit \(n)")
        }
        for n in [3, 4, 5, 12, 17] {                     // AF RF SQL RFPOWER AGC
            #expect(masks.set & Self.bit(n) != 0, "bit \(n)")
        }
    }

    /// The X6100 and X6200 declare MICGAIN but not MONITOR_GAIN, NB or IF.
    @Test(arguments: [RadioDefinition.Xiegu.x6100, .Xiegu.x6200])
    func x108gFamilyRefusesWhatX108GLevelsOmits(radio: RadioDefinition) async throws {
        let (handler, mock) = try await session(radio)
        for name in ["MONITOR_GAIN", "NB", "IF", "APF", "ANTIVOX"] {
            #expect(await handler.handle(.setLevel(name: name, value: "0.5")).returnCode == .notSupported, "L \(name)")
            #expect(await handler.handle(.getLevel(name: name)).returnCode == .notSupported, "l \(name)")
        }
        #expect(await mock.recordedWrites.isEmpty)
        let masks = await handler.hamlibLevelMasks()
        #expect(masks.set & Self.bit(37) == 0 && masks.set & Self.bit(38) == 0)
        #expect(masks.set & Self.bit(13) != 0)            // MICGAIN
    }

    /// The bridge's own tokens are not Hamlib levels and are not gated here.
    @Test func ownTokensAreNotHamlibLevels() {
        #expect(RigctldCommandHandler.hamlibLevelBit(forToken: "IF_SHIFT") == nil)
        #expect(RigctldCommandHandler.hamlibLevelBit(forToken: "IFFILTER") == nil)
        #expect(RigctldCommandHandler.hamlibLevelBit(forToken: "NB") == 38)
        #expect(RigctldCommandHandler.hamlibLevelBit(forToken: "MICGAIN") == 13)
    }
}
