import Foundation
import Testing
@testable import RigControl

/// QMX behaviour against Hamlib's dedicated QMX backend
/// (`rigs/kenwood/qmx.c`, upstream master c615128f2; commits cd545fb9f,
/// 0c7609ec3, fa018a65c). Cases mirror `tests/testqmx.c` where the library
/// exposes the same operation.
@Suite struct QRPLabsQMXHamlibParityTests {

    private func make(_ change: @Sendable (isolated QMXSimulatorTransport) -> Void = { _ in })
        async throws -> (QMXSimulatorTransport, QRPLabsQMXProtocol) {
        let transport = QMXSimulatorTransport()
        let radio = QRPLabsQMXProtocol(transport: transport)
        try await radio.connect()
        await transport.configure(change)
        await transport.resetWrites()
        return (transport, radio)
    }

    // MARK: - Mode table (qmx.c:113-122)

    @Test(arguments: [
        (Mode.lsb, Character("1")), (.usb, "2"), (.cw, "3"), (.am, "5"),
        (.dataUSB, "6"), (.cwR, "7"), (.dataLSB, "9"),
    ])
    func modeTableMatchesHamlib(mode: Mode, code: Character) async throws {
        let (transport, radio) = try await make { $0.mode = "3" }
        try await radio.setMode(mode, vfo: .b)
        #expect(await transport.mode == code)
        #expect(try await radio.getMode(vfo: .b) == mode)
        #expect(await transport.unexpected.isEmpty)
    }

    @Test(arguments: [Mode.fm, .rtty, .rttyR, .dataFM])
    func unsupportedModeIsRejectedBeforeWriting(mode: Mode) async throws {
        let (transport, radio) = try await make()
        await #expect(throws: RigError.self) { try await radio.setMode(mode, vfo: .a) }
        #expect(await transport.writes.isEmpty)
    }

    @Test func swrTuneReadsAsUnavailable() async throws {
        // qmx.c:170 returns -RIG_ENAVAIL for MD8 rather than a protocol error.
        let (_, radio) = try await make { $0.mode = "8" }
        do {
            _ = try await radio.getMode(vfo: .a)
            Issue.record("MD8 must not decode as a mode")
        } catch RigError.unsupportedOperation {
        } catch {
            Issue.record("Expected unsupportedOperation, got \(error)")
        }
    }

    // MARK: - MD confirmation (qmx.c:236-241)

    @Test func modeChangeIsConfirmedByReadback() async throws {
        let (transport, radio) = try await make { $0.mode = "3"; $0.silentlyIgnoredMode = "5" }
        await #expect(throws: RigError.self) { try await radio.setMode(.am, vfo: .a) }
        #expect(await transport.writes == ["MD5;", "ID;", "MD;"])
        #expect(try await radio.getMode(vfo: .a) == .cw)
    }

    @Test func confirmedModeChangeReadsMDAfterVerification() async throws {
        let (transport, radio) = try await make { $0.mode = "3" }
        try await radio.setMode(.usb, vfo: .a)
        #expect(await transport.writes == ["MD2;", "ID;", "MD;"])
    }

    @Test func firmwareWithoutAMRejectsMD5() async throws {
        let (transport, radio) = try await make { $0.mode = "3"; $0.noAM = true }
        await #expect(throws: RigError.self) { try await radio.setMode(.am, vfo: .a) }
        #expect(await transport.mode == "3")
    }

    // MARK: - VFO and split routing (qmx.c:332-451)

    @Test func splitOnSelectsFR2() async throws {
        let (transport, radio) = try await make { $0.selection = 1 }
        try await radio.setSplit(true)
        #expect(await transport.writes == ["FR2;", "ID;"])
        #expect(await transport.selection == 2)
        #expect(try await radio.getSplit())
    }

    @Test(arguments: [(0, "FR0;"), (1, "FR1;"), (2, "FR0;")])
    func splitOffSelectsCurrentReceiveVFO(selection: Int, command: String) async throws {
        // qmx.c:379-385: RIG_VFO_CURR resolves through FR, then set_vfo.
        let (transport, radio) = try await make { $0.selection = selection }
        try await radio.setSplit(false)
        #expect(await transport.writes == ["FR;", command, "ID;"])
        #expect(await transport.selection == (selection == 1 ? 1 : 0))
    }

    @Test(arguments: [(0, false, VFO.a), (1, false, .b), (2, true, .b)])
    func splitStatusReadsSPFRFT(selection: Int, enabled: Bool, tx: VFO) async throws {
        let (transport, radio) = try await make { $0.selection = selection }
        let routing = try await radio.getSplitRouting()
        #expect(routing.enabled == enabled && routing.txVFO == tx)
        #expect(await transport.writes == ["SP;", "FR;", "FT;"])
        #expect(try await radio.getSplit() == enabled)
    }

    @Test func frontPanelRaceRetriesUntilCoherent() async throws {
        let (transport, radio) = try await make { $0.selection = 2; $0.raceToSimplexA = true }
        let routing = try await radio.getSplitRouting()
        #expect(!routing.enabled && routing.txVFO == .a)
        #expect(await transport.writes.count == 6)
    }

    @Test func impossibleSelectionFailsAfterThreeAttempts() async throws {
        let (transport, radio) = try await make { $0.forceBadSplit = true }
        await #expect(throws: RigError.self) { try await radio.getSplit() }
        #expect(await transport.writes.count == 9)
    }

    @Test(arguments: [(0, VFO.a), (1, .b), (2, .a)])
    func selectedVFOReadsFR(selection: Int, vfo: VFO) async throws {
        let (transport, radio) = try await make { $0.selection = selection }
        let reader: any ReadsSelectedVFO = radio
        #expect(try await reader.selectedVFO() == vfo)
        #expect(await transport.writes == ["FR;"])
    }

    // MARK: - rigctld bridge

    private func bridge(_ change: @Sendable (isolated QMXSimulatorTransport) -> Void = { _ in })
        async throws -> (QMXSimulatorTransport, RigController, RigctldCommandHandler) {
        let transport = QMXSimulatorTransport()
        let rig = try RigController(radio: .QRPLabs.qmx, transport: transport)
        try await rig.connect()
        await transport.configure(change)
        await transport.resetWrites()
        return (transport, rig, RigctldCommandHandler(rigController: rig))
    }

    private func run(_ line: String, _ handler: RigctldCommandHandler) async throws -> RigctldResponse {
        await handler.handle(try RigctldRequest.parse(line, parser: RigctldCommandParser()))
    }

    @Test func globalMetersAreTargetableOnVFOB() async throws {
        // qmx.c:627-628 RIG_TARGETABLE_LEVEL: SW and PC are global, so a
        // VFO-B level read neither switches VFO nor fails.
        let (transport, _, handler) = try await bridge { $0.selection = 2; $0.swr = 121; $0.power = 45 }
        let swr = try await run("l VFOB SWR", handler)
        #expect(swr.returnCode == .ok)
        #expect(swr.data.first.flatMap(Double.init).map { abs($0 - 1.21) < 0.001 } == true)
        let watts = try await run("l VFOB RFPOWER_METER_WATTS", handler)
        #expect(watts.returnCode == .ok)
        #expect(await transport.writes == ["SW;", "PC;"])
        #expect(await transport.selection == 2)
    }

    @Test func splitModeUsesTheSharedMode() async throws {
        // qmx.c:293-321: set/get_split_mode act on the single shared MD.
        let (transport, _, handler) = try await bridge { $0.selection = 2; $0.mode = "3" }
        #expect(try await run("X PKTUSB 0", handler).returnCode == .ok)
        #expect(await transport.mode == "6")
        let get = try await run("x", handler)
        #expect(get.returnCode == .ok && get.data.first == "PKTUSB")
        #expect(await transport.selection == 2)
    }

    @Test func splitVFOReportsSimplexBTransmitVFO() async throws {
        // qmx.c:426-446 reports FT as the TX VFO, VFO B on simplex B.
        let (_, _, handler) = try await bridge { $0.selection = 1 }
        let response = try await run("s", handler)
        #expect(response.formatDefault() == "0\nVFOB\n")
    }
}
