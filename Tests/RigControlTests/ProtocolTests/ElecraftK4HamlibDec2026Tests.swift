import Foundation
import Testing
@testable import RigControl

/// K4 fixes ported from Hamlib upstream master `c615128f2` (December 2026,
/// all in `rigs/kenwood/k3.c`, tested upstream in `tests/testelecraft.c`):
///
/// - `c7f2f3f0a`: transverter frequencies use the full 11-digit `FA`/`FB`
///   field, 100 kHz through 99 999 999 999 Hz, in both directions.
/// - `d5b95d29e`: one nominal power scale (10 W, or 110 W with the PA),
///   `PCX` reads with explicit units, `PCnnnL` through 10 W.
/// - `5ea476381`: split mode keeps the split state, mute is confirmed,
///   VOX replies must match the operating mode's group.
///
/// Mock-tested only; the K4 is definition-only.
@Suite struct ElecraftK4HamlibDec2026Tests {

    private static func ascii(_ s: String) -> Data { Data(s.utf8) }
    private static let id = ascii("ID017;")

    /// An `OM` reply: `OM` plus 13 option characters, with `P` for the PA.
    private static func om(pa: Bool) -> Data {
        ascii("OM" + (pa ? "AP" : "A-") + String(repeating: "-", count: 10) + "4;")
    }

    private func make(confirmWindow: TimeInterval? = 10) async throws -> (MockTransport, ElecraftProtocol) {
        let mock = MockTransport()
        let proto = try #require(RadioDefinition.Elecraft.k4.createProtocol(transport: mock) as? ElecraftProtocol)
        await proto.overrideK4ConfirmWindow(confirmWindow)
        try await proto.connect()
        await mock.reset()
        return (mock, proto)
    }

    private func sent(_ mock: MockTransport) async -> [String] {
        await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: - c7f2f3f0a: transverter frequencies

    @Test(arguments: [
        (UInt64(28_074_000), UInt64(144_200_000), VFO.a),
        (144_200_000, 14_074_000, .a),
        (28_074_000, 10_368_100_000, .b),
        (28_074_000, 100_000, .a),
        (28_074_000, 99_999_999_999, .a),
    ])
    func transverterFrequencyIsWrittenAndConfirmed(initial: UInt64, requested: UInt64, vfo: VFO) async throws {
        let (mock, k4) = try await make()
        let tag = vfo == .b ? "FB" : "FA"
        let initialReply = Self.ascii(String(format: "\(tag)%011llu;", initial))
        let requestedReply = Self.ascii(String(format: "\(tag)%011llu;", requested))
        await mock.setChunkedResponse([initialReply, Self.id, requestedReply, requestedReply])
        try await k4.setFrequency(requested, vfo: vfo)
        #expect(await sent(mock) == [
            "\(tag);", String(format: "\(tag)%011llu;", requested), "ID;", "\(tag);", "\(tag);",
        ])
    }

    @Test(arguments: [UInt64(0), 99_999, 100_000_000_000])
    func frequencyOutsideTheCATFieldIsRejectedWithoutIO(hz: UInt64) async throws {
        let (mock, k4) = try await make()
        do {
            try await k4.setFrequency(hz, vfo: .a)
            Issue.record("\(hz) Hz was accepted")
        } catch RigError.invalidParameter {
        } catch {
            Issue.record("expected invalidParameter, got \(error)")
        }
        #expect(await sent(mock).isEmpty)
    }

    // MARK: - d5b95d29e: nominal power scale

    @Test(arguments: [
        (false, 5, "PC050L;"), (false, 10, "PC100L;"), (true, 10, "PC100L;"),
        (true, 11, "PC011H;"), (true, 50, "PC050H;"), (true, 100, "PC100H;"),
    ])
    func setPowerSelectsTheLowRangeThroughTenWatts(pa: Bool, watts: Int, command: String) async throws {
        let (mock, k4) = try await make()
        await mock.setChunkedResponse([Self.om(pa: pa), Self.ascii("PC010L;"), Self.id])
        try await k4.setPower(watts)
        #expect(await sent(mock) == ["OM;", "PCX;", command, "ID;"])
    }

    @Test func setPowerAboveTheNominalScaleIsRejected() async throws {
        let (mock, k4) = try await make()
        await mock.setChunkedResponse([Self.om(pa: false)])
        await #expect(throws: RigError.self) { try await k4.setPower(50) }
        #expect(await sent(mock) == ["OM;"])
    }

    @Test func setPowerIsNotSubmittedOnATransverterBand() async throws {
        let (mock, k4) = try await make()
        await mock.setChunkedResponse([Self.om(pa: true), Self.ascii("PC050X;")])
        do {
            try await k4.setPower(50)
            Issue.record("transverter power range was accepted")
        } catch RigError.unsupportedOperation {
        }
        #expect(await sent(mock) == ["OM;", "PCX;"])
    }

    @Test(arguments: [
        (false, "PC050L;", 5), (false, "PC055L;", 6), (false, "PC100L;", 10),
        (true, "PC011H;", 11), (true, "PC110H;", 110),
    ])
    func getPowerReadsExplicitUnits(pa: Bool, reply: String, watts: Int) async throws {
        let (mock, k4) = try await make()
        await mock.setChunkedResponse([Self.om(pa: pa), Self.ascii(reply)])
        #expect(try await k4.getPower() == watts)
        #expect(await sent(mock) == ["OM;", "PCX;"])
    }

    @Test(arguments: [
        (true, "PC0a0L;"), (true, "PC000L;"), (true, "PC101L;"), (false, "PC011H;"),
        (true, "PC111H;"), (true, "PC050Z;"), (true, "PC050;"), (true, "PC0500L;"),
        (true, "PC101X;"),
    ])
    func getPowerRejectsMalformedOrOutOfScaleReplies(pa: Bool, reply: String) async throws {
        let (mock, k4) = try await make()
        await mock.setChunkedResponse([Self.om(pa: pa), Self.ascii(reply)])
        await #expect(throws: RigError.invalidResponse) { _ = try await k4.getPower() }
    }

    @Test func getPowerOnATransverterBandIsUnavailable() async throws {
        let (mock, k4) = try await make()
        await mock.setChunkedResponse([Self.om(pa: true), Self.ascii("PC050X;")])
        do {
            _ = try await k4.getPower()
            Issue.record("transverter power range was read as HF power")
        } catch RigError.unsupportedOperation {
        }
    }

    @Test(arguments: [
        (false, 20, 0.2), (false, 100, 1.0), (true, 200, 20.0 / 110.0),
        (true, 1100, 1.0), (true, 1110, 1.0),
    ])
    func relativeForwardPowerUsesTheNominalScale(pa: Bool, raw: Int, normalized: Double) async throws {
        let (mock, k4) = try await make()
        await mock.setChunkedResponse([Self.om(pa: pa), Self.ascii(String(format: "PO%04d;", raw))])
        let reading = try await k4.getRFPowerOut()
        #expect(abs(reading.normalized - normalized) < 1e-9)
        #expect(reading.watts == Double(raw) / 10)
        #expect(await sent(mock) == ["OM;", "PO;"])
    }

    @Test func rigctldRFPowerUsesTheNominalScale() async throws {
        let rig = try RigController(radio: .Elecraft.k4, connection: .mock)
        try await rig.connect()
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)

        // 0.5 of 110 W is 55 W: the high range.
        await mock.setChunkedResponse([Self.om(pa: true), Self.ascii("PC010L;"), Self.id])
        #expect(await handler.handle(.setLevel(name: "RFPOWER", value: "0.5")).returnCode == .ok)
        #expect(await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
                == ["OM;", "PCX;", "PC055H;", "ID;"])

        // 0.5 of 10 W is 5 W: the low range, in tenths.
        await mock.reset()
        await mock.setChunkedResponse([Self.om(pa: false), Self.ascii("PC010L;"), Self.id])
        #expect(await handler.handle(.setLevel(name: "RFPOWER", value: "0.5")).returnCode == .ok)
        #expect(await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) }
                == ["OM;", "PCX;", "PC050L;", "ID;"])

        await mock.reset()
        await mock.setChunkedResponse([Self.om(pa: true), Self.ascii("PC055H;")])
        #expect(await handler.handle(.getLevel(name: "RFPOWER")).data == ["0.500000"])

        await mock.reset()
        await mock.setChunkedResponse([Self.om(pa: false)])
        #expect(await handler.handle(.power2mW(power: 0.5, frequency: 14_200_000, mode: "USB")).data == ["5000"])
        await mock.setChunkedResponse([Self.om(pa: true)])
        #expect(await handler.handle(.mW2power(powerMW: 11_000, frequency: 14_200_000, mode: "USB")).data
                == ["0.100000"])
    }

    // MARK: - 5ea476381: mute, VOX and split mode

    @Test func muteIsConfirmedWithoutRepeatingTheToggle() async throws {
        let (mock, k4) = try await make()
        await mock.setChunkedResponse([Self.ascii("AG030;"), Self.id, Self.ascii("AG000;")])
        try await k4.setFunction(.mute, enabled: true)
        #expect(await sent(mock) == ["AG;", "AG0;", "ID;", "AG;"])
    }

    @Test func muteThatDidNotTakeIsReportedAsRejected() async throws {
        let (mock, k4) = try await make()
        await mock.setChunkedResponse([Self.ascii("AG000;"), Self.id, Self.ascii("AG000;")])
        do {
            try await k4.setFunction(.mute, enabled: false)
            Issue.record("an unconfirmed unmute was reported as success")
        } catch RigError.commandFailed {
        }
        #expect(await sent(mock) == ["AG;", "AG/;", "ID;", "AG;"])
    }

    @Test(arguments: [
        ("MD2;", nil, "VXV1;", true), ("MD3;", nil, "VXC0;", false),
        ("MD7;", nil, "VXC1;", true), ("MD6;", "DT0;", "VXD1;", true),
        ("MD6;", "DT2;", "VXC1;", true), ("MD9;", "DT3;", "VXC0;", false),
        ("MD9;", "DT1;", "VXD0;", false),
    ] as [(String, String?, String, Bool)])
    func voxReadMatchesTheOperatingModeGroup(md: String, dt: String?, vx: String, enabled: Bool) async throws {
        let (mock, k4) = try await make()
        await mock.setChunkedResponse(([md, dt, vx] as [String?]).compactMap { $0 }.map(Self.ascii))
        #expect(try await k4.getFunction(.vox) == enabled)
        #expect(await sent(mock) == (dt == nil ? ["MD;", "VX;"] : ["MD;", "DT;", "VX;"]))
    }

    @Test(arguments: [
        ("MD2;", nil, "VXC1;"), ("MD6;", "DT0;", "VXV1;"), ("MD6;", "DT2;", "VXD1;"),
        ("MD8;", nil, "VXV1;"), ("MD6;", "DT4;", "VXD1;"), ("MD3;", nil, "VXC2;"),
    ] as [(String, String?, String)])
    func voxReplyFromAnotherGroupIsRejected(md: String, dt: String?, vx: String) async throws {
        let (mock, k4) = try await make()
        await mock.setChunkedResponse(([md, dt, vx] as [String?]).compactMap { $0 }.map(Self.ascii))
        await #expect(throws: RigError.invalidResponse) { _ = try await k4.getFunction(.vox) }
    }

    @Test func rigctldSplitModeWritesVFOBAndRestoresTheObservedSplit() async throws {
        let rig = try RigController(radio: .Elecraft.k4, connection: .mock)
        try await rig.connect()
        // Same wide window as `make()`: the real one second covers both FT
        // confirmation reads and the 50 ms pause between them, and a loaded CI
        // runner can stall the pause past it (run 51191406566).
        let k4 = try #require(await rig.rawProtocol as? ElecraftProtocol)
        await k4.overrideK4ConfirmWindow(10)
        let mock = try #require(await rig.rawProtocol.transport as? MockSerialTransport)
        await mock.reset()
        let handler = RigctldCommandHandler(rigController: rig)
        // Split on; the mode change cancels it; split is put back with FT alone.
        await mock.setChunkedResponse([
            "FT1;", "ID017;", "ID017;", "MD$6;", "DT$0;", "FT0;",
            "FT0;", "ID017;", "FT1;", "FT1;",
        ].map(Self.ascii))
        #expect(await handler.handle(.setSplitMode(mode: "PKTUSB", passband: nil)).returnCode == .ok)
        #expect(await mock.recordedWrites.map { String(decoding: $0, as: UTF8.self) } == [
            "FT;", "MD$6;", "ID;", "DT$0;", "ID;", "MD$;", "DT$;", "FT;",
            "FT;", "FT1;", "ID;", "FT;", "FT;",
        ])
    }

    @Test func splitModeTheRadioDidNotTakeIsRejectedAfterCheckingSplit() async throws {
        let (mock, k4) = try await make()
        await mock.setChunkedResponse([
            "FT0;", "ID017;", "ID017;", "MD$2;", "FT0;",
        ].map(Self.ascii))
        do {
            try await k4.setK4SplitMode(.dataUSB)
            Issue.record("a rejected split mode was reported as success")
        } catch RigError.commandFailed {
        }
        #expect(await sent(mock) == ["FT;", "MD$6;", "ID;", "DT$0;", "ID;", "MD$;", "FT;"])
    }
}
