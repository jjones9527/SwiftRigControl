import Foundation
import Testing
@testable import RigControl

/// TM-D710 / TM-V71 parameters (Hamlib `tmd710_set_parm` / `tmd710_get_parm`,
/// tmd710.c:2819-2926): fields 1, 26 and 37 of the 42-field `MU` record.
@Suite struct TMParameterTests {

    private static func cr(_ s: String) -> Data { Data((s + "\r").utf8) }

    private func record(_ edit: (inout [String]) -> Void = { _ in }) -> [String] {
        var fields = Array(repeating: "0", count: 42)
        fields[3] = "7"     // untouched neighbours must survive
        fields[28] = "1F"   // a hex key field
        edit(&fields)
        return fields
    }

    private func wire(_ fields: [String]) -> String { "MU " + fields.joined(separator: ",") }

    private func connect(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        return (rig, mock)
    }

    @Test(arguments: [RadioDefinition.Kenwood.tmD710, .Kenwood.tmV71])
    func declaresHamlibsThreeParameters(radio: RadioDefinition) async throws {
        let (rig, _) = try await connect(radio)
        #expect(await rig.readableParameters == [.autoPowerOff, .backlight, .beep])
        #expect(await rig.writableParameters == [.autoPowerOff, .backlight, .beep])
    }

    @Test func readsDecodeTheirFields() async throws {
        let (rig, mock) = try await connect(.Kenwood.tmD710)
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(wire(record {
            $0[0] = "1"; $0[25] = "4"; $0[36] = "5"
        })))
        #expect(try await rig.parameter(.beep) == 1)
        #expect(try await rig.parameter(.backlight) == 0.5)
        #expect(try await rig.parameter(.autoPowerOff) == 180)      // special-cased in Hamlib
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(wire(record { $0[36] = "3" })))
        #expect(try await rig.parameter(.autoPowerOff) == 90)
    }

    @Test func writesUseHamlibsThresholdsAndKeepOtherFields() async throws {
        let (rig, mock) = try await connect(.Kenwood.tmV71)
        let original = record()
        for (parameter, value, index, expected) in [
            (HamlibParameter.beep, 1.0, 0, "1"), (.beep, 0, 0, "0"),
            (.backlight, 0.5, 25, "4"), (.backlight, 1, 25, "8"),
            (.autoPowerOff, 180, 36, "5"), (.autoPowerOff, 121, 36, "5"), (.autoPowerOff, 120, 36, "4"),
            (.autoPowerOff, 61, 36, "3"), (.autoPowerOff, 31, 36, "2"), (.autoPowerOff, 1, 36, "1"), (.autoPowerOff, 0, 36, "0"),
        ] {
            var expectedFields = original
            expectedFields[index] = expected
            let command = wire(expectedFields)
            await mock.reset()
            await mock.setResponse(for: Self.cr("MU"), response: Self.cr(wire(original)))
            await mock.setResponse(for: Self.cr(command), response: Self.cr(command))
            try await rig.setParameter(parameter, value: value)
            #expect(await mock.recordedWrites == [Self.cr("MU"), Self.cr(command)], "\(parameter) \(value)")
        }
    }

    @Test func malformedRecordsAreRejectedBeforeWriting() async throws {
        let (rig, mock) = try await connect(.Kenwood.tmD710)
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr("MU " + Array(repeating: "0", count: 41).joined(separator: ",")))
        await #expect(throws: RigError.invalidResponse) { try await rig.setParameter(.beep, value: 1) }
        #expect(await mock.recordedWrites == [Self.cr("MU")])
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(wire(record { $0[36] = "6" })))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.parameter(.autoPowerOff) }
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(wire(record { $0[25] = "9" })))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.parameter(.backlight) }
    }

    @Test func rigctldUsesHamlibFormats() async throws {
        let (rig, mock) = try await connect(.Kenwood.tmD710)
        let handler = RigctldCommandHandler(rigController: rig)
        await mock.setResponse(for: Self.cr("MU"), response: Self.cr(wire(record { $0[25] = "2"; $0[36] = "1" })))
        #expect(await handler.handle(.getParm(name: "BACKLIGHT")).data == ["0.250000"])
        #expect(await handler.handle(.getParm(name: "APO")).data == ["30"])
        // BACKLIGHT 1<<2, BEEP 1<<4, APO 1<<1.
        #expect(await handler.hamlibParameterMasks().get == 0x16)
    }
}
