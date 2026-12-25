import Foundation
import Testing
@testable import RigControl

/// IF shift (`14 04`, Hamlib `RIG_LEVEL_IF`) is gated by
/// ``RigCapabilities/supportsIFShift``. On the 2026-12-25 bench the IC-7100
/// and IC-7600 both NAKed `14 04` and the library threw `invalidResponse`;
/// they have twin PBT instead. Every radio driven by ``IcomCIVProtocol`` now
/// carries the flag from its Hamlib backend's `has_set_level` (at
/// ba5c3640c, only `ic703.c:37`, `ic910.c:114`, `icf8101.c:200` and
/// `ic7100.c:71` declare `RIG_LEVEL_IF`), except the IC-7100, whose CI-V
/// reference has no `14 04` and whose bench radio NAKs it.
@Suite struct IcomIFShiftGateTests {

    /// Icom-protocol radios whose IF shift is honoured.
    static let ifShiftRadios: Set<String> = ["Icom IC-703", "Icom IC-910H", "Icom IC-F8101"]

    /// Hamlib declares it but the radio does not have it.
    static let hamlibOverridden: Set<String> = ["Icom IC-7100"]

    static var icomProtocolRadios: [RadioDefinition] {
        RadioDefinition.allSupportedRadios.filter {
            $0.createProtocol(transport: MockSerialTransport()) is IcomCIVProtocol
        }
    }

    /// The flag follows Hamlib's declaration for every CI-V catalog radio.
    @Test func flagFollowsHamlibOnEveryCIVRadio() throws {
        let radios = Self.icomProtocolRadios
        #expect(radios.count > 40)
        for radio in radios {
            let declared = HamlibLevelManifest.entries[radio.fullName]?.set.contains(.ifShift) ?? false
            let expected = declared && !Self.hamlibOverridden.contains(radio.fullName)
            #expect(radio.capabilities.supportsIFShift == expected, "\(radio.fullName)")
            #expect(radio.capabilities.supportsIFShift == Self.ifShiftRadios.contains(radio.fullName),
                    "\(radio.fullName)")
        }
        // Everything in the override list really is declared by Hamlib.
        for name in Self.hamlibOverridden {
            #expect(HamlibLevelManifest.entries[name]?.set.contains(.ifShift) == true, "\(name)")
        }
    }

    private func connect(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = try #require(await proto.transport as? MockSerialTransport)
        await mock.reset()
        return (rig, mock)
    }

    /// The bench radios refuse before anything is written, on every path:
    /// the API, the bridge's `IF_SHIFT` token and Hamlib's `IF`.
    @Test(arguments: [RadioDefinition.Icom.ic7100(), .Icom.ic7600(), .Icom.ic9700(), .Icom.id51()])
    func twinPBTRadiosRefuseWithoutIO(_ radio: RadioDefinition) async throws {
        let (rig, mock) = try await connect(radio)
        await #expect(throws: RigError.self) { try await rig.setIFShift(50) }
        do {
            try await rig.setIFShift(50)
        } catch let error as RigError {
            guard case .unsupportedOperation = error else {
                Issue.record("expected unsupportedOperation, got \(error)")
                return
            }
        }
        await #expect(throws: RigError.self) { _ = try await rig.ifShift() }
        #expect(await rig.readableHamlibLevels.contains(.ifShift) == false)
        #expect(await rig.writableHamlibLevels.contains(.ifShift) == false)

        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.setLevel(name: "IF_SHIFT", value: "0.5")).returnCode != .ok)
        #expect(await handler.handle(.getLevel(name: "IF_SHIFT")).returnCode != .ok)
        #expect(await handler.handle(.setLevel(name: "IF", value: "128")).returnCode == .notSupported)
        #expect(await handler.handle(.getLevel(name: "IF")).returnCode != .ok)
        // `h` reads only the served levels, which no longer include IF.
        #expect(await handler.servedHamlibLevelMasks().get & (1 << 6) == 0)
        #expect(await mock.recordedWrites.isEmpty)
    }

    /// dump_state still prints the IC-7100's Hamlib mask (IF included), as
    /// rigctld would; only the served masks drop it.
    @Test func ic7100DumpStateStillReportsHamlibsMask() async throws {
        let (rig, _) = try await connect(.Icom.ic7100())
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.hamlibLevelMasks().set & (1 << 6) != 0)
    }

    /// A radio that has it still sends `14 04`.
    @Test func ic703StillSendsIFShift() async throws {
        let (rig, mock) = try await connect(.Icom.ic703())
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let address = await proto.civAddress
        let sent = Data([0xFE, 0xFE, address, 0xE0, 0x14, 0x04, 0x01, 0x28, 0xFD])
        await mock.setResponse(for: sent, response: Data([0xFE, 0xFE, 0xE0, address, 0xFB, 0xFD]))
        try await rig.setIFShift(50)
        #expect(await mock.recordedWrites == [sent])
    }

    /// The dummy radio keeps IF shift by default and honours `false`.
    @Test func dummyHonoursTheFlag() async throws {
        let on = try RigController(radio: .dummy(), connection: .mock)
        try await on.connect()
        try await on.setIFShift(60)
        #expect(try await on.ifShift() == 60)
        let off = try RigController(radio: .dummy(capabilities: RigCapabilities(supportsIFShift: false)),
                                    connection: .mock)
        try await off.connect()
        await #expect(throws: RigError.self) { try await off.setIFShift(60) }
    }

    /// Capabilities encoded before the flag existed decode with IF shift on.
    @Test func olderEncodingDecodesAsSupported() throws {
        let encoded = try JSONEncoder().encode(RigCapabilities())
        #expect(!String(decoding: encoded, as: UTF8.self).contains("ifShift"))
        #expect(try JSONDecoder().decode(RigCapabilities.self, from: encoded).supportsIFShift)
        let off = try JSONEncoder().encode(RigCapabilities(supportsIFShift: false))
        #expect(try JSONDecoder().decode(RigCapabilities.self, from: off).supportsIFShift == false)
    }
}
