import Foundation
import Testing
@testable import RigControl

/// FTX-1 exchange integrity, ported from Hamlib upstream master c615128f2
/// (`tests/testnewcatset.c`): the checked `PC` and `EX` exchanges, the
/// resync after an exchange that stopped early, and power rounding.
@Suite struct FTX1ExchangeTests {

    private func thrown(_ body: () async throws -> Void) async -> RigError? {
        do { try await body(); return nil } catch let error as RigError { return error } catch { return nil }
    }

    private func isTimeout(_ error: RigError?) -> Bool {
        if case .timeout? = error { return true }
        return false
    }

    private func connect(_ radio: FTX1Radio) async throws -> YaesuCATProtocol {
        let proto = try #require(RadioDefinition.Yaesu.ftx1.createProtocol(transport: radio) as? YaesuCATProtocol)
        try await proto.connect()
        await radio.clearWrites()
        return proto
    }

    // MARK: - PC (RF power)

    /// Hamlib 65085e27f / 5ee2c622a: `AI;`, the setting, `PC;`, `ID;`.
    @Test func powerSettingIsReadBack() async throws {
        let radio = FTX1Radio()
        await radio.script("PC;", ["PC1006;"], ["PC1005;"])
        let ftx1 = try await connect(radio)
        try await ftx1.setPower(5)
        #expect(await radio.writes == ["PC;", "AI;", "PC1005;", "PC;", "ID;"])
    }

    /// Hamlib f3ee70597 / 65085e27f: a late `ID0840;` from an earlier
    /// exchange must not end this one before the radio's own `?;`.
    @Test func lateIDReplyDoesNotHideARefusal() async throws {
        let radio = FTX1Radio()
        await radio.script("PC;", ["PC1006;"])
        await radio.script("PC1005;", ["?;"])
        let ftx1 = try await connect(radio)
        await radio.deliverLate(["ID0840;"])
        let error = await thrown { try await ftx1.setPower(5) }
        guard case .commandFailed("Radio rejected PC1005;")? = error else {
            Issue.record("expected a refusal, got \(String(describing: error))"); return
        }
    }

    /// Hamlib 5ee2c622a: a readback above the setting means it didn't take.
    @Test func powerReadBackAboveTheSettingIsRejected() async throws {
        let radio = FTX1Radio()
        await radio.script("PC;", ["PC1006;"], ["PC1006;"])
        let ftx1 = try await connect(radio)
        await #expect(throws: RigError.self) { try await ftx1.setPower(5) }
    }

    /// Hamlib 9c1ad5fac accepts a lower readback only when the MAX POWER
    /// menus explain it; we accept any lower readback from the same head
    /// (needs-decision, see YaesuCATProtocol+FTX1Power.swift).
    @Test func powerReadBackBelowTheSettingIsTheRadiosLimit() async throws {
        let radio = FTX1Radio()
        await radio.script("PC;", ["PC2075;"], ["PC2050;"])
        let ftx1 = try await connect(radio)
        try await ftx1.setPower(100)
    }

    /// Hamlib 65085e27f: with AI on, the radio's echo of the change and other
    /// unrequested frames are skipped; the last PC frame is the readback.
    @Test func autoInformationFramesAreSkipped() async throws {
        let radio = FTX1Radio()
        await radio.script("AI;", ["AI1;"])
        await radio.script("PC;", ["PC2075;"], ["PC2049;"])
        await radio.script("PC2049;", ["PC2049;", "FA014074000;"])
        let ftx1 = try await connect(radio)
        try await ftx1.setPower(49)
    }

    /// Hamlib 5ee2c622a: with AI off, an unexpected reply is a protocol
    /// error, tried once more.
    @Test func unexpectedReplyIsTriedOnceMore() async throws {
        let radio = FTX1Radio()
        await radio.script("PC;", ["PC1006;"], ["PC1005;"])
        await radio.script("PC1005;", ["FA014074000;"], [])
        let ftx1 = try await connect(radio)
        try await ftx1.setPower(5)
        #expect(await radio.writes.filter { $0 == "PC1005;" }.count == 2)
    }

    /// Hamlib 4ddd3c7d1: after a PC exchange that timed out, its replies
    /// arrive late; a marker read skips them before the next exchange.
    @Test func resyncAfterAPowerExchangeThatStoppedEarly() async throws {
        let radio = FTX1Radio()
        await radio.script("PC;", ["PC1006;"], ["PC1006;"], ["PC1006;"], ["PC1005;"])
        await radio.script("PC1005;", ["?;"], [])
        await radio.script("EX040102;", ["EX04010201;"])
        let ftx1 = try await connect(radio)
        await radio.withholdReplies(from: "AI;")
        #expect(isTimeout(await thrown { try await ftx1.setPower(5) }))
        // The first exchange's "AI0; ?; PC1006; ID0840;" now arrive late.
        try await ftx1.setPower(5)
        let writes = await radio.writes
        #expect(Array(writes.suffix(6)) == ["EX040102;", "PC;", "AI;", "PC1005;", "PC;", "ID;"])
    }

    /// Hamlib a52850917: SPA-1 power rounds to whole watts, not down.
    @Test func spa1PowerRoundsToTheNearestWatt() async throws {
        let radio = FTX1Radio()
        await radio.script("PC;", ["PC2050;"], ["PC2023;"])
        let ftx1 = try await connect(radio)
        // 22.9 W: Hamlib's 0.05 + 18 * 0.01 lands just below 23 in float.
        let watts = try await ftx1.setDynamicPowerFraction(0.229)
        #expect(watts == 23)
        #expect(await radio.writes.contains("PC2023;"))
    }

    /// Hamlib 5ee2c622a `ftx1_parse_power`: the radio sends `PC1ddd`,
    /// `PC1d.d` and `PC2ddd` only (`ftx1_audio.c:240-266@c615128f2`).
    @Test(arguments: ["PC110.0;", "PC1 5.0;", "PC12.50;"])
    func powerRepliesOutsideTheRadiosFormsThrow(reply: String) async throws {
        let radio = FTX1Radio()
        await radio.script("PC;", [reply])
        let ftx1 = try await connect(radio)
        let error = await thrown { _ = try await ftx1.getPower() }
        guard case .invalidResponse? = error else {
            Issue.record("expected invalidResponse, got \(String(describing: error))"); return
        }
    }

    /// Hamlib a0dc55d87: no head, no scale (`-RIG_ENAVAIL`), rather than
    /// guessing the SPA-1's 100 W.
    @Test func powerConversionNeedsTheHead() async throws {
        let radio = FTX1Radio()
        await radio.script("PC;", ["?;"])
        let rig = try RigController(radio: .Yaesu.ftx1, transport: radio)
        try await rig.connect()
        let handler = RigctldCommandHandler(rigController: rig)
        #expect(await handler.handle(.power2mW(power: 0.5, frequency: 14_074_000, mode: "USB")).returnCode == .notSupported)
        #expect(await handler.handle(.mW2power(powerMW: 5000, frequency: 14_074_000, mode: "USB")).returnCode == .notSupported)
    }

    // MARK: - EX (menu items)

    /// Hamlib 7794ae412 / d737b6f90: set_ts goes through the checked EX path.
    @Test func dialStepIsReadBack() async throws {
        let radio = FTX1Radio()
        await radio.script("EX030601;", ["EX0306012;"])
        let ftx1 = try await connect(radio)
        try await ftx1.setReceiverSetting(.tuningStep, value: 20, vfo: .a)
        #expect(await radio.writes == ["MD0;", "AI;", "EX0306012;", "EX030601;", "ID;"])
    }

    /// Hamlib d737b6f90: a value the radio didn't keep is rejected.
    @Test func dialStepTheRadioDidNotKeepIsRejected() async throws {
        let radio = FTX1Radio()
        await radio.script("EX030601;", ["EX0306011;"])
        let ftx1 = try await connect(radio)
        await #expect(throws: RigError.self) {
            try await ftx1.setReceiverSetting(.tuningStep, value: 20, vfo: .a)
        }
    }

    /// Hamlib 7794ae412: the radio answers `?;` to FM DIAL STEP 4-6 over CAT
    /// even when it holds that value; the readback decides.
    @Test func fmDialStepTheRadioAlreadyHoldsIsAccepted() async throws {
        let radio = FTX1Radio()
        await radio.script("MD0;", ["MD04;"])
        await radio.script("EX0306035;", ["?;"])
        await radio.script("EX030603;", ["EX0306035;"])
        let ftx1 = try await connect(radio)
        try await ftx1.setReceiverSetting(.tuningStep, value: 25000, vfo: .a)
    }

    /// Hamlib d737b6f90: `?;` to the setting and to the read, twice, is a
    /// refusal; once could be a lost read reply, so it is tried again.
    @Test func dialStepRefusedTwiceIsRejected() async throws {
        let radio = FTX1Radio()
        await radio.script("MD0;", ["MD04;"])
        await radio.script("EX0306035;", ["?;"])
        await radio.script("EX030603;", ["?;"])
        let ftx1 = try await connect(radio)
        let error = await thrown { try await ftx1.setReceiverSetting(.tuningStep, value: 25000, vfo: .a) }
        guard case .commandFailed("Radio rejected EX0306035;")? = error else {
            Issue.record("expected a refusal, got \(String(describing: error))"); return
        }
        // Two refusals in one exchange decide it; it isn't sent again.
        #expect(await radio.writes.filter { $0 == "EX0306035;" }.count == 1)
    }

    /// Hamlib fa61aaf89: set_rptr_offs rounds to the menu's step (10 kHz on
    /// 28 and 50 MHz, 50 kHz on 144 and 430 MHz) instead of letting the radio
    /// round down silently, or refusing.
    @Test(arguments: [("FA029000000;", 605_000, "EX0103160610;"), ("FA029000000;", 604_999, "EX0103160600;"),
                      ("FA145500000;", 625_000, "EX0103180013;"), ("FA051000000;", 1_234_567, "EX0103171230;")])
    func repeaterOffsetRoundsToTheMenuStep(frequency: String, hz: Int, command: String) async throws {
        let radio = FTX1Radio()
        await radio.script("FA;", [frequency])
        let address = String(command.prefix(8)) + ";"
        await radio.script(address, [command])
        let ftx1 = try await connect(radio)
        try await ftx1.setReceiverSetting(.repeaterOffset, value: hz, vfo: .a)
        #expect(await radio.writes == ["FA;", "AI;", command, address, "ID;"])
    }

    /// Hamlib a8b4d4fd3 / 72d2200d2 / 76082c81c: after an EX exchange that
    /// stopped early, the next menu read resyncs before reading the mode, and
    /// the marker rotates.
    @Test func menuReadsResyncAfterAnExchangeThatStoppedEarly() async throws {
        let radio = FTX1Radio()
        await radio.script("EX030601;", ["EX0306011;"], ["EX0306012;"])
        await radio.script("EX040102;", ["EX04010201;"])
        await radio.script("EX040103;", ["EX04010300;"])
        let ftx1 = try await connect(radio)
        await radio.withholdReplies(from: "AI;")
        #expect(isTimeout(await thrown { try await ftx1.setReceiverSetting(.tuningStep, value: 20, vfo: .a) }))
        // Late "AI0; EX0306011; ID0840;" would otherwise answer MD0;.
        #expect(try await ftx1.receiverSetting(.tuningStep, vfo: .a) == 20)
        #expect(Array(await radio.writes.suffix(3)) == ["EX040102;", "MD0;", "EX030601;"])

        await radio.withholdReplies(from: "AI;")
        #expect(isTimeout(await thrown { try await ftx1.setReceiverSetting(.tuningStep, value: 20, vfo: .a) }))
        _ = try await ftx1.receiverSetting(.tuningStep, vfo: .a)
        #expect(await radio.writes.contains("EX040103;"))
    }

    /// Hamlib 72d2200d2: the tuner-type reads (`ftx1_get_ex_menu`) resync too.
    @Test func tunerTypeReadsResync() async throws {
        let radio = FTX1Radio()
        await radio.script("EX030601;", ["EX0306011;"])
        await radio.script("EX040102;", ["EX04010201;"])
        await radio.script("PC;", ["PC2050;"])
        await radio.script("EX030704;", ["EX0307040;"])
        await radio.script("EX030701;", ["EX0307013;"])
        let ftx1 = try await connect(radio)
        await radio.withholdReplies(from: "AI;")
        #expect(isTimeout(await thrown { try await ftx1.setReceiverSetting(.tuningStep, value: 20, vfo: .a) }))
        try await ftx1.performVFOOperation(.tune)
        #expect(await radio.writes.contains("AC123;"))
    }
}

/// An FTX-1 that answers in order. Each write appends its scripted replies
/// (one list per write, the last repeated) to the read stream; a read with
/// nothing to read times out; flush empties the stream. Replies withheld
/// from a timed-out exchange arrive late, on the next write after its flush.
actor FTX1Radio: SerialTransport {
    private(set) var writes: [String] = []
    private var scripts: [String: [[String]]] = [
        "AI;": [["AI0;"]], "ID;": [["ID0840;"]], "MD0;": [["MD02;"]], "PC;": [["PC1006;"]],
    ]
    private var stream: [String] = []
    private var late: [String] = []
    private var withholdFrom: String?
    private var withholding = false
    private var armed = false
    private var opened = false

    var isOpen: Bool { opened }
    func open() { opened = true }
    func close() { opened = false }
    func setDTR(_ enabled: Bool) {}
    func setRTS(_ enabled: Bool) {}
    func clearWrites() { writes.removeAll() }

    func script(_ command: String, _ replies: [String]...) { scripts[command] = replies }
    /// `frames` arrive on the first write after the next flush.
    func deliverLate(_ frames: [String]) {
        late += frames
        armed = false
    }

    /// Replies to `command` and every write after it, until a flush, are
    /// held back (the exchange times out) and arrive late.
    func withholdReplies(from command: String) { withholdFrom = command }

    func flush() {
        stream.removeAll()
        withholding = false
        armed = true
    }

    func write(_ data: Data) throws {
        let command = String(decoding: data, as: UTF8.self)
        writes.append(command)
        if command == withholdFrom {
            withholding = true
            withholdFrom = nil
            armed = false
        }
        if armed, !withholding, !late.isEmpty {
            stream += late
            late.removeAll()
            armed = false
        }
        guard var queue = scripts[command], let replies = queue.first else { return }
        if queue.count > 1 {
            queue.removeFirst()
            scripts[command] = queue
        }
        if withholding { late += replies } else { stream += replies }
    }

    func read(timeout: TimeInterval) throws -> Data {
        guard !stream.isEmpty else { throw RigError.timeout }
        return Data(stream.removeFirst().utf8)
    }

    func readUntil(terminator: UInt8, timeout: TimeInterval) throws -> Data {
        try read(timeout: timeout)
    }
}
