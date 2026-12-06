import Foundation
import Testing
@testable import RigControl

/// TH-F6A / TH-F7E parameters (Hamlib `th_set_parm` / `th_get_parm`, th.c:1008-1115).
@Suite struct THFParameterTests {

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }

    private func connect(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (rig, mock)
    }

    @Test(arguments: [RadioDefinition.Kenwood.thF6A, .Kenwood.thF7E])
    func declaresHamlibsThreeParameters(radio: RadioDefinition) async throws {
        let (rig, _) = try await connect(radio)
        #expect(await rig.writableParameters == [.autoPowerOff, .beep, .backlight])
        #expect(await rig.readableParameters == [.autoPowerOff, .beep, .backlight])
    }

    @Test func writesUseHamlibsThresholds() async throws {
        let (rig, mock) = try await connect(.Kenwood.thF6A)
        for (parameter, value, wire) in [
            (HamlibParameter.beep, 1.0, "BEP 1"), (.beep, 0, "BEP 0"),
            (.backlight, 0.25, "LMP 1"), (.backlight, 0, "LMP 0"),
            (.autoPowerOff, 31, "APO 2"), (.autoPowerOff, 30, "APO 1"), (.autoPowerOff, 1, "APO 1"), (.autoPowerOff, 0, "APO 0"),
        ] {
            await mock.reset()
            await mock.setResponse(for: Self.cr(wire), response: Self.cr(wire))
            try await rig.setParameter(parameter, value: value)
            #expect(await mock.recordedWrites == [Self.cr(wire)], "\(parameter) \(value)")
        }
    }

    @Test func readsDecodeTheStatusDigit() async throws {
        let (rig, mock) = try await connect(.Kenwood.thF6A)
        await mock.setResponse(for: Self.cr("APO"), response: Self.cr("APO 2"))
        #expect(try await rig.parameter(.autoPowerOff) == 60)
        await mock.setResponse(for: Self.cr("BEP"), response: Self.cr("BEP 1"))
        #expect(try await rig.parameter(.beep) == 1)
        await mock.setResponse(for: Self.cr("LMP"), response: Self.cr("LMP 0"))
        #expect(try await rig.parameter(.backlight) == 0)
        await mock.setResponse(for: Self.cr("APO"), response: Self.cr("APO 7"))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.parameter(.autoPowerOff) }
        await mock.setResponse(for: Self.cr("BEP"), response: Self.cr("LMP 1"))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.parameter(.beep) }
    }

    @Test func rigctldFramesAndMasks() async throws {
        let (rig, mock) = try await connect(.Kenwood.thF7E)
        let handler = RigctldCommandHandler(rigController: rig)
        await mock.setResponse(for: Self.cr("LMP"), response: Self.cr("LMP 1"))
        #expect(await handler.handle(.getParm(name: "BACKLIGHT")).data == ["1.000000"])
        await mock.setResponse(for: Self.cr("APO"), response: Self.cr("APO 1"))
        #expect(await handler.handle(.getParm(name: "APO")).data == ["30"])
        // APO 1<<1, BACKLIGHT 1<<2, BEEP 1<<4.
        #expect(await handler.hamlibParameterMasks().get == 0x16)
    }

    @Test func otherKenwoodHandheldsServeNone() async throws {
        let (rig, _) = try await connect(.Kenwood.thd74)
        #expect(await rig.writableParameters.isEmpty)
    }
}
