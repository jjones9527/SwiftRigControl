import Foundation
import Testing
@testable import RigControl

/// The control band at connect and on `v` for the TM-D710(G) / TM-V71(A)
/// and TH-F6A / TH-F7E, as Hamlib ba5c3640c: rig_open reads the VFO after
/// the backend's open (rig.c:2182). TM family: `BC` → `BC c,p`, then
/// `VM c` → `VM c,m` (tmd710.c:678-772, 1906-1937). TH-F family: `BC` →
/// `BC c` / `BC c,x`, then `VMC c` → `VMC c,m` (th.c:500-584,
/// thf6a.c:293-326). Through v1.6.0 these radios sent nothing at connect,
/// and the bridge addressed band A whatever the radio's control band.
@Suite struct KenwoodMobileControlBandTests {

    private let parser = RigctldCommandParser()

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }

    private func connected(_ radio: RadioDefinition, script: [String: String])
        async throws -> (RigController, RigctldCommandHandler, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        for (command, reply) in script { await mock.setResponse(for: Self.cr(command), response: Self.cr(reply)) }
        try await rig.connect()
        return (rig, RigctldCommandHandler(rigController: rig), mock)
    }

    private func writes(_ mock: MockSerialTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: - TM-D710(G) / TM-V71(A)

    @Test(arguments: [RadioDefinition.Kenwood.tmD710, .Kenwood.tmV71])
    func tmConnectReadsBCThenVM(radio: RadioDefinition) async throws {
        let (rig, _, mock) = try await connected(
            radio, script: ["ID": "ID TM-V71", "AI": "AI 0", "BC": "BC 1,0", "VM 1": "VM 1,0"])
        // kenwood_open's `ID` and `AI` exchange on the TM-V71(A) only;
        // tmd710_open sends none (KenwoodAutoInformationTests).
        let probe = radio.model == "TM-V71(A)" ? ["ID\r", "AI\r", "AI0\r", "ID\r"] : []
        #expect(await writes(mock) == probe + ["BC\r", "VM 1\r"])
        #expect(await rig.lastSelectedVFO() == .b)
    }

    @Test func tmUntargetedFrequencyReadAddressesTheControlBand() async throws {
        let (_, handler, mock) = try await connected(.Kenwood.tmD710, script: ["BC": "BC 1,0", "VM 1": "VM 1,0"])
        await mock.reset()
        await mock.setResponse(for: Self.cr("FO 1"),
                               response: Self.cr("FO 1,0446000000,0,0,0,0,0,0,08,08,000,00000000,0"))
        let request = try RigctldRequest.parse("f", parser: parser)
        #expect(await handler.handle(request).formatDefault() == "446000000\n")
        #expect(await writes(mock) == ["FO 1\r"])
    }

    @Test(arguments: ["0", "1", "2"])
    func tmBandInMemoryOrCallModeStillReportsTheBand(mode: String) async throws {
        let (rig, _, _) = try await connected(.Kenwood.tmD710, script: ["BC": "BC 1,1", "VM 1": "VM 1,\(mode)"])
        #expect(await rig.lastSelectedVFO() == .b)
    }

    @Test(arguments: [
        ["BC": "BC 1,0", "VM 1": "VM 1,3"],   // WX mode: RIG_EVFO in Hamlib
        ["BC": "BC 1,0", "VM 1": "?"],
        ["BC": "BC 2,0"],
        ["BC": "?"],
        [:],                                  // no answer at all
    ])
    func tmConnectSucceedsOnBandAWhenTheReadFails(script: [String: String]) async throws {
        let (rig, _, _) = try await connected(.Kenwood.tmD710, script: script)
        #expect(await rig.isConnected)
        #expect(await rig.lastSelectedVFO() == .a)
    }

    @Test func tmGetVFOFollowsTheFrontPanel() async throws {
        let (_, handler, mock) = try await connected(.Kenwood.tmV71, script: ["BC": "BC 0,0", "VM 0": "VM 0,0"])
        await mock.reset()
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 1,1"))
        await mock.setResponse(for: Self.cr("VM 1"), response: Self.cr("VM 1,1"))
        let request = try RigctldRequest.parse("v", parser: parser)
        #expect(await handler.handle(request).formatDefault() == "VFOB\n")
        #expect(await writes(mock) == ["BC\r", "VM 1\r"])
    }

    // MARK: - TH-F6A / TH-F7E

    @Test(arguments: [RadioDefinition.Kenwood.thF6A, .Kenwood.thF7E])
    func thfConnectReadsBCThenVMC(radio: RadioDefinition) async throws {
        let (rig, _, mock) = try await connected(
            radio, script: ["ID": "ID TH-F6", "AI": "AI 0", "BC": "BC 1", "VMC 1": "VMC 1,0"])
        // The `AI` exchange follows a TH-F6 reply on the TH-F6A only; the
        // TH-F7E definition takes it for another radio.
        let ai = radio.model == "TH-F6A" ? ["AI\r", "AI0\r", "ID\r"] : []
        #expect(await writes(mock) == ["ID\r"] + ai + ["BC\r", "VMC 1\r"])
        #expect(await rig.lastSelectedVFO() == .b)
    }

    /// th.c:526-537 also takes the six-character `BC c,x` form.
    @Test func thfAcceptsTheSixCharacterBCReply() async throws {
        let (rig, _, mock) = try await connected(
            .Kenwood.thF6A, script: ["ID": "ID TH-F6", "AI": "AI 0", "BC": "BC 1,0", "VMC 1": "VMC 1,4"])
        #expect(await writes(mock) == ["ID\r", "AI\r", "AI0\r", "ID\r", "BC\r", "VMC 1\r"])
        #expect(await rig.lastSelectedVFO() == .b)
    }

    @Test(arguments: [
        ["BC": "BC 1", "VMC 1": "VMC 1,5"],   // unknown mode: RIG_EVFO in Hamlib
        ["BC": "BC 1", "VMC 1": "N"],
        ["BC": "BC 1;0"],
        ["BC": "BC 2"],
        [:],
    ])
    func thfConnectSucceedsOnBandAWhenTheReadFails(script: [String: String]) async throws {
        let (rig, _, _) = try await connected(.Kenwood.thF7E, script: script)
        #expect(await rig.isConnected)
        #expect(await rig.lastSelectedVFO() == .a)
    }

    @Test func thfGetVFOReadsTheRadio() async throws {
        let (_, handler, mock) = try await connected(.Kenwood.thF6A, script: ["BC": "BC 0", "VMC 0": "VMC 0,0"])
        await mock.reset()
        await mock.setResponse(for: Self.cr("BC"), response: Self.cr("BC 1"))
        await mock.setResponse(for: Self.cr("VMC 1"), response: Self.cr("VMC 1,2"))
        let request = try RigctldRequest.parse("v", parser: parser)
        #expect(await handler.handle(request).formatDefault() == "VFOB\n")
        #expect(await writes(mock) == ["BC\r", "VMC 1\r"])
    }
}
