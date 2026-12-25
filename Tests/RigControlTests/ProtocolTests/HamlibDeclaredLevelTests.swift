import Foundation
import Testing
@testable import RigControl

/// The bridge answers `L` / `l` on every catalog radio as rigctld does: a
/// level the Hamlib backend does not declare is refused before anything is
/// sent, `L` with `RPRT -11` (`rigctl_parse.c:4398-4407` at ba5c3640c) and
/// `l` with `RPRT -1` (`rigctl_parse.c:4505-4514`; measured with
/// `rigctld -m 3088` on simxiegug90). dump_state reports Hamlib's masks.
/// Mock-tested only.
@Suite struct HamlibDeclaredLevelTests {

    private func session(_ radio: RadioDefinition) async throws -> (RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connectAnsweringK2()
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
            let get = await handler.handle(.getLevel(name: name))
            #expect(get.formatDefault() == "RPRT -1\n", "l \(name)")
        }
        for name in ["ALC", "COMP_METER", "RFPOWER_METER"] {
            #expect(await handler.handle(.getLevel(name: name)).returnCode == .invalidParam, "l \(name)")
        }
        // Read-only meters are never settable (RIG_LEVEL_SET, rig.h:1208).
        #expect(await handler.handle(.setLevel(name: "SWR", value: "1")).returnCode == .notSupported)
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

    /// The generated masks match the hand-built Xiegu table they replace:
    /// `G90_LEVELS` (`rigs/icom/xiegu.c:141`) and `X108G_LEVELS` (`xiegu.c:54`),
    /// with STRENGTH emulated from RAWSTR (`src/rig.c:1397-1403`).
    @Test func xieguMasksMatchTheHamlibLevelLists() {
        let masks = HamlibLevelManifest.masks
        #expect(masks["Xiegu G90"]?.get == 0x5402_583B && masks["Xiegu G90"]?.set == 0x2_583B)
        for name in ["Xiegu X6100", "Xiegu X6200"] {
            #expect(masks[name]?.get == 0x10_7427_7F3F && masks[name]?.set == 0x10_0027_7F3F, "\(name)")
        }
    }

    /// dump_state reports Hamlib's masks, including levels the bridge does not serve.
    @Test(arguments: [RadioDefinition.Xiegu.g90, .Icom.ic7100(), .Elecraft.k2, .Kenwood.thd72A])
    func dumpStateMasksAreHamlibs(radio: RadioDefinition) async throws {
        let (handler, _) = try await session(radio)
        let masks = await handler.hamlibLevelMasks()
        let declared = try #require(HamlibLevelManifest.masks[radio.fullName])
        #expect(masks.get == declared.get && masks.set == declared.set)
    }

    /// The X6100 and X6200 declare MICGAIN but not MONITOR_GAIN, NB or IF.
    @Test(arguments: [RadioDefinition.Xiegu.x6100, .Xiegu.x6200])
    func x108gFamilyRefusesWhatX108GLevelsOmits(radio: RadioDefinition) async throws {
        let (handler, mock) = try await session(radio)
        for name in ["MONITOR_GAIN", "NB", "IF", "APF", "ANTIVOX"] {
            #expect(await handler.handle(.setLevel(name: name, value: "0.5")).returnCode == .notSupported, "L \(name)")
            #expect(await handler.handle(.getLevel(name: name)).returnCode == .invalidParam, "l \(name)")
        }
        #expect(await mock.recordedWrites.isEmpty)
        let masks = await handler.hamlibLevelMasks()
        #expect(masks.set & Self.bit(37) == 0 && masks.set & Self.bit(38) == 0)
        #expect(masks.set & Self.bit(13) != 0)            // MICGAIN
    }

    /// The K2's caps (`k2.c`) declare PREAMP ATT SQL RFPOWER KEYSPD AGC and
    /// STRENGTH; the bridge used to serve AF, RF, NR and NB and read RAWSTR.
    @Test func k2RefusesWhatHamlibDoesNotDeclare() async throws {
        let (handler, mock) = try await session(.Elecraft.k2)
        for name in ["AF", "RF", "NR", "NB"] {
            #expect(await handler.handle(.setLevel(name: name, value: "0.5")).returnCode == .notSupported, "L \(name)")
            #expect(await handler.handle(.getLevel(name: name)).returnCode == .invalidParam, "l \(name)")
        }
        #expect(await handler.handle(.getLevel(name: "RAWSTR")).returnCode == .invalidParam)
        #expect(await mock.recordedWrites.isEmpty)
        let masks = await handler.hamlibLevelMasks()
        #expect(masks.get & Self.bit(30) != 0)            // STRENGTH stays readable
    }

    /// The ID-51's caps declare AF SQL RFPOWER MICGAIN VOXGAIN and RAWSTR
    /// (STRENGTH emulated); the bridge used to serve ATT, COMP, MONITOR_GAIN,
    /// NB, NR, PREAMP and RF.
    @Test func id51RefusesWhatHamlibDoesNotDeclare() async throws {
        let (handler, mock) = try await session(.Icom.id51())
        for name in ["ATT", "COMP", "MONITOR_GAIN", "NB", "NR", "PREAMP", "RF"] {
            #expect(await handler.handle(.setLevel(name: name, value: "0.5")).returnCode == .notSupported, "L \(name)")
            #expect(await handler.handle(.getLevel(name: name)).returnCode == .invalidParam, "l \(name)")
        }
        #expect(await mock.recordedWrites.isEmpty)
        #expect(await handler.hamlibLevelMasks().get & Self.bit(30) != 0)
    }

    /// Radios outside Hamlib's catalog mapping keep the bridge's own masks
    /// and are not gated.
    @Test func radiosWithoutAHamlibModelAreNotGated() {
        #expect(HamlibLevelManifest.masks["QRP Labs QCX/QDX"] == nil)
        #expect(HamlibLevelManifest.masks["DL2MAN truSDX"] == nil)
    }

    /// The library API keeps the levels the bridge now refuses.
    @Test func libraryStillSetsMicGainOnTheG90() async throws {
        let rig = try RigController(radio: .Xiegu.g90, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let sent = Data([0xFE, 0xFE, 0x88, 0xE0, 0x14, 0x0B, 0x01, 0x28, 0xFD])   // 50 % = code 128
        await mock.setResponse(for: sent, response: Data([0xFE, 0xFE, 0xE0, 0x88, 0xFB, 0xFD]))
        try await rig.setMicGain(50)
        #expect(await mock.recordedWrites == [sent])
    }

    /// The bridge's own tokens are not Hamlib levels and are not gated here.
    @Test func ownTokensAreNotHamlibLevels() {
        #expect(RigctldCommandHandler.hamlibLevelBit(forToken: "IF_SHIFT") == nil)
        #expect(RigctldCommandHandler.hamlibLevelBit(forToken: "IFFILTER") == nil)
        #expect(RigctldCommandHandler.hamlibLevelBit(forToken: "NB") == 38)
        #expect(RigctldCommandHandler.hamlibLevelBit(forToken: "MICGAIN") == 13)
    }
}
