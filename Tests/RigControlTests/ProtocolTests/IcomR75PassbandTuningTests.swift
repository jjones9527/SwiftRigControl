import Foundation
import Testing
@testable import RigControl

/// IC-R75 `PBT_IN` / `PBT_OUT` are in Hz around code 128 in Hamlib, not
/// 0..1: icom_set_level sends `(int)(val.f / 10.0 + 128)` capped at 255
/// (`icom.c:3767-3777` at 814b01163), and icom_get_level reads 255 as
/// +1280 Hz and anything else as `(code - 128) * 10` (`icom.c:4951-4968`).
/// The codes below were worked out with that C expression. Through the
/// 2026-12-22 digest we treated them as 0..1, and the bridge refused Hz.
@Suite struct IcomR75PassbandTuningTests {

    private func make() async throws -> (RigController, RigctldCommandHandler, MockSerialTransport, UInt8) {
        let rig = try RigController(radio: .Icom.icR75(), connection: .mock)
        try await rig.connect()
        let proto = try #require(await rig.rawProtocol as? IcomCIVProtocol)
        let mock = await proto.transport as! MockSerialTransport
        await mock.reset()
        return (rig, RigctldCommandHandler(rigController: rig), mock, await proto.civAddress)
    }

    private func frame(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, address, 0xE0] + body + [0xFD]) }
    private func reply(_ address: UInt8, _ body: [UInt8]) -> Data { Data([0xFE, 0xFE, 0xE0, address] + body + [0xFD]) }

    @Test(arguments: [
        ("-150", [UInt8(0x01), 0x13]), ("0", [0x01, 0x28]), ("15", [0x01, 0x29]), ("-15", [0x01, 0x26]),
        ("1270", [0x02, 0x55]), ("1280", [0x02, 0x55]), ("5000", [0x02, 0x55]),
        ("-1280", [0x00, 0x00]), ("-1285", [0x00, 0x00]), ("123.4", [0x01, 0x40]),
    ])
    func rigctldSetsHertz(value: String, bcd: [UInt8]) async throws {
        let (_, handler, mock, address) = try await make()
        for (name, sub) in [("PBT_IN", UInt8(0x07)), ("PBT_OUT", 0x08)] {
            await mock.reset()
            let set = frame(address, [0x14, sub] + bcd)
            await mock.setResponse(for: set, response: reply(address, [0xFB]))
            let response = await handler.handle(.setLevel(name: name, value: value))
            #expect(response.returnCode == .ok, "L \(name) \(value)")
            #expect(await mock.recordedWrites == [set], "L \(name) \(value)")
        }
    }

    @Test(arguments: [
        ([UInt8(0x01), 0x13], "-150.000000"), ([0x01, 0x28], "0.000000"), ([0x02, 0x55], "1280.000000"),
        ([0x02, 0x54], "1260.000000"), ([0x00, 0x00], "-1280.000000"),
    ])
    func rigctldReadsHertz(bcd: [UInt8], printed: String) async throws {
        let (_, handler, mock, address) = try await make()
        for (name, sub) in [("PBT_IN", UInt8(0x07)), ("PBT_OUT", 0x08)] {
            await mock.setResponse(for: frame(address, [0x14, sub]), response: reply(address, [0x14, sub] + bcd))
            #expect(await handler.handle(.getLevel(name: name)).data == [printed], "l \(name)")
        }
    }

    /// Hamlib would send a negative code as malformed BCD at -1290 Hz and
    /// below; that, and a non-number, is refused with nothing written.
    @Test(arguments: ["-1290", "-5000", "nan", "inf"])
    func outOfRangeIsRefusedBeforeIO(value: String) async throws {
        let (rig, handler, mock, _) = try await make()
        let response = await handler.handle(.setLevel(name: "PBT_IN", value: value))
        #expect(response.returnCode != .ok, "L PBT_IN \(value)")
        if let number = Double(value) {
            await #expect(throws: RigError.self) { try await rig.setLevel(.pbtOuter, value: number) }
        }
        #expect(await mock.recordedWrites.isEmpty)
    }

    @Test func unitIsHertzOnlyOnTheR75() async throws {
        let (rig, _, _, _) = try await make()
        #expect(await rig.hamlibLevelUnit(.pbtInner) == .real)
        #expect(await rig.hamlibLevelUnit(.pbtOuter) == .real)
        #expect(await rig.hamlibLevelUnit(.audioGain) == .normalized)

        let ic7600 = try RigController(radio: .Icom.ic7600(), connection: .mock)
        #expect(await ic7600.hamlibLevelUnit(.pbtInner) == .normalized)
        // Other Icoms keep the 0..1 window: 1.5 is refused.
        let handler = RigctldCommandHandler(rigController: ic7600)
        try await ic7600.connect()
        #expect(await handler.handle(.setLevel(name: "PBT_IN", value: "1.5")).returnCode != .ok)
    }
}
