import Foundation
import Testing
@testable import RigControl

/// Icom radio parameters (Hamlib `icom_set_parm` / `icom_get_parm`) with the
/// CI-V addresses from each backend's extcmds table (Hamlib `bdd8272`).
@Suite struct IcomParameterWireTests {

    private func make(_ radio: RadioDefinition) async throws -> (RigController, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: radio, connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = await proto.transport as! MockSerialTransport
        await mock.reset()
        return (rig, mock, await proto.civAddress)
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }

    @Test func ic7300BacklightWritesScaledBCD() async throws {
        let (rig, mock, address) = try await make(.Icom.ic7300())
        // ic7300.c:148: 1A 05 00 81, CMD_DAT_LVL, 2 bytes; the nearest code to
        // 0.5 * 255 is 128 (icom_level_code, icom.c:3405-3418 at 814b01163).
        let wire = frame(address, [0x1A, 0x05, 0x00, 0x81, 0x01, 0x28])
        await mock.setResponse(for: wire, response: reply(address, [0xFB]))
        try await rig.setParameter(.backlight, value: 0.5)
        #expect(await mock.recordedWrites == [wire])
    }

    @Test func ic7300BacklightReadsRawOver255() async throws {
        let (rig, mock, address) = try await make(.Icom.ic7300())
        await mock.setResponse(for: frame(address, [0x1A, 0x05, 0x00, 0x81]),
                               response: reply(address, [0x1A, 0x05, 0x00, 0x81, 0x01, 0x28]))
        #expect(abs(try await rig.parameter(.backlight) - 128.0 / 255) < 1e-12)
    }

    @Test func timeIsHourMinuteBCD() async throws {
        let (rig, mock, address) = try await make(.Icom.ic7300())
        // ic7300.c:150: 1A 05 00 95, CMD_DAT_TIM; 13:45 is 49,500 s.
        let wire = frame(address, [0x1A, 0x05, 0x00, 0x95, 0x13, 0x45])
        await mock.setResponse(for: wire, response: reply(address, [0xFB]))
        try await rig.setParameter(.time, value: 49_500)
        #expect(await mock.recordedWrites == [wire])
        await mock.setResponse(for: frame(address, [0x1A, 0x05, 0x00, 0x95]),
                               response: reply(address, [0x1A, 0x05, 0x00, 0x95, 0x13, 0x45]))
        #expect(try await rig.parameter(.time) == 49_500)
        await mock.setResponse(for: frame(address, [0x1A, 0x05, 0x00, 0x95]),
                               response: reply(address, [0x1A, 0x05, 0x00, 0x95, 0x25, 0x00]))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.parameter(.time) }
    }

    @Test func booleanReadsAnyNonZeroAsOne() async throws {
        let (rig, mock, address) = try await make(.Icom.ic7300())
        await mock.setResponse(for: frame(address, [0x1A, 0x05, 0x00, 0x23]),
                               response: reply(address, [0x1A, 0x05, 0x00, 0x23, 0x01]))
        #expect(try await rig.parameter(.beep) == 1)
    }

    @Test func mismatchedReplyIsRejected() async throws {
        let (rig, mock, address) = try await make(.Icom.ic7300())
        await mock.setResponse(for: frame(address, [0x1A, 0x05, 0x00, 0x23]),
                               response: reply(address, [0x1A, 0x05, 0x00, 0x24, 0x01]))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.parameter(.beep) }
    }

    @Test func ic7760BacklightUsesLevelCommand() async throws {
        let (rig, mock, address) = try await make(.Icom.ic7760())
        // ic7760.c: BACKLIGHT is 14 19 (C_CTL_LVL / S_LVL_BRIGHT).
        let wire = frame(address, [0x14, 0x19, 0x02, 0x55])
        await mock.setResponse(for: wire, response: reply(address, [0xFB]))
        try await rig.setParameter(.backlight, value: 1)
        #expect(await mock.recordedWrites == [frame(address, [0x14, 0x19, 0x02, 0x55])])
    }

    @Test func ic746ProAndIC7400UseTheirOwnAddresses() async throws {
        // ic746.c:347: 1A 05 02 (backlight) and 1A 05 06 (beep).
        for radio in [RadioDefinition.Icom.ic746PRO(), .Icom.ic7400()] {
            let (rig, mock, address) = try await make(radio)
            #expect(await rig.writableParameters == [.backlight, .beep])
            let backlight = frame(address, [0x1A, 0x05, 0x02, 0x01, 0x28])
            let beep = frame(address, [0x1A, 0x05, 0x06, 0x01])
            await mock.setResponse(for: backlight, response: reply(address, [0xFB]))
            await mock.setResponse(for: beep, response: reply(address, [0xFB]))
            try await rig.setParameter(.backlight, value: 0.5)
            try await rig.setParameter(.beep, value: 1)
            #expect(await mock.recordedWrites == [backlight, beep])
            await mock.setResponse(for: frame(address, [0x1A, 0x05, 0x02]),
                                   response: reply(address, [0x1A, 0x05, 0x02, 0x02, 0x55]))
            #expect(try await rig.parameter(.backlight) == 1)
        }
    }

    @Test func icR75WritesSetModeItems() async throws {
        let (rig, mock, address) = try await make(.Icom.icR75())
        #expect(await rig.writableParameters == [.autoPowerOff, .backlight, .beep, .time])
        // icr75.c:494-535. 90 minutes is 01 30; 49,530 s is 13:45:30.
        let wires = [[0x33, 0x01, 0x30], [0x21, 0x01, 0x28], [0x02, 0x01], [0x27, 0x13, 0x45, 0x30]]
            .map { frame(address, [0x1A, 0x02] + $0.map { UInt8($0) }) }
        for wire in wires { await mock.setResponse(for: wire, response: reply(address, [0xFB])) }
        try await rig.setParameter(.autoPowerOff, value: 90)
        try await rig.setParameter(.backlight, value: 0.5)
        try await rig.setParameter(.beep, value: 1)
        try await rig.setParameter(.time, value: 49_530)
        #expect(await mock.recordedWrites == wires)
    }

    @Test func icR75ReadsMinutesAndSeconds() async throws {
        let (rig, mock, address) = try await make(.Icom.icR75())
        await mock.setResponse(for: frame(address, [0x1A, 0x02, 0x33]),
                               response: reply(address, [0x1A, 0x02, 0x33, 0x23, 0x59]))
        #expect(try await rig.parameter(.autoPowerOff) == 1439)
        await mock.setResponse(for: frame(address, [0x1A, 0x02, 0x27]),
                               response: reply(address, [0x1A, 0x02, 0x27, 0x13, 0x45, 0x30]))
        #expect(try await rig.parameter(.time) == 49_530)
        await mock.setResponse(for: frame(address, [0x1A, 0x02, 0x27]),
                               response: reply(address, [0x1A, 0x02, 0x27, 0x13, 0x45, 0x60]))
        await #expect(throws: RigError.invalidResponse) { _ = try await rig.parameter(.time) }
    }

    @Test func ic7760BacklightReadsThroughTheLevelCommand() async throws {
        let (rig, mock, address) = try await make(.Icom.ic7760())
        await mock.setResponse(for: frame(address, [0x14, 0x19]),
                               response: reply(address, [0x14, 0x19, 0x01, 0x27]))
        #expect(abs(try await rig.parameter(.backlight) - 127.0 / 255) < 1e-12)
    }

    @Test func declaredSetsFollowHamlibMasks() async throws {
        let (c7300, _, _) = try await make(.Icom.ic7300())
        #expect(await c7300.writableParameters == [.backlight, .beep, .screensaver, .time, .afif, .keyerType])
        // IC-7000's mask declares APO and BACKLIGHT but its extcmds only
        // implement TIME, so only TIME is served.
        let (c7000, _, _) = try await make(.Icom.ic7000())
        #expect(await c7000.writableParameters == [.time])
        // IC-7410 declares BACKLIGHT with no extcmds row.
        let (c7410, _, _) = try await make(.Icom.ic7410())
        #expect(await c7410.writableParameters.isEmpty)
    }

    @Test func unsupportedAndOutOfRangeDoNoIO() async throws {
        let (rig, mock, _) = try await make(.Icom.ic7300())
        await #expect(throws: RigError.self) { try await rig.setParameter(.afifLAN, value: 1) }
        await #expect(throws: RigError.self) { try await rig.setParameter(.backlight, value: 1.5) }
        await #expect(throws: RigError.self) { try await rig.setParameter(.beep, value: 0.5) }
        await #expect(throws: RigError.self) { try await rig.setParameter(.keyerType, value: 3) }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func rigctldPrintsHamlibFormats() async throws {
        let (rig, mock, address) = try await make(.Icom.ic7300())
        let handler = RigctldCommandHandler(rigController: rig)
        await mock.setResponse(for: frame(address, [0x1A, 0x05, 0x01, 0x64]),
                               response: reply(address, [0x1A, 0x05, 0x01, 0x64, 0x02]))
        #expect(await handler.handle(.getParm(name: "KEYERTYPE")).data == ["PADDLE"])
        await mock.setResponse(for: frame(address, [0x1A, 0x05, 0x00, 0x81]),
                               response: reply(address, [0x1A, 0x05, 0x00, 0x81, 0x02, 0x55]))
        #expect(await handler.handle(.getParm(name: "BACKLIGHT")).data == ["1.000000"])
        await mock.setResponse(for: frame(address, [0x1A, 0x05, 0x01, 0x64]), response: reply(address, [0xFB]))
        #expect(await handler.handle(.setParm(name: "KEYERTYPE", value: "BUG")).returnCode == .ok)
        #expect(await handler.handle(.setParm(name: "NOPE", value: "1")).returnCode == .invalidParam)
        #expect(await handler.handle(.setParm(name: "KEYERTYPE", value: "WIGGLE")).returnCode == .invalidParam)
        // IC-7300: BACKLIGHT 1<<2, BEEP 1<<4, TIME 1<<5, SCREENSAVER 1<<8, AFIF 1<<9, KEYERTYPE 1<<11.
        #expect(await handler.hamlibParameterMasks().set == 0xB34)
    }
}
